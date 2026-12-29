## glTF 2.0 Subset Importer & Exporter (SPEC §13).
##
## Owns: src/mesh/gltf.nim
## Features:
## - Embedded base64 data URI buffer (`data:application/octet-stream;base64,...`)
## - Nodes with TRS (`translation`, `rotation`, `scale`) or column-major `matrix`
## - Parent-child hierarchy, shared meshes, nonuniform scale, rotated children
## - PBR `pbrMetallicRoughness` (`baseColorFactor`, `metallicFactor`, `roughnessFactor`)
##   and `emissiveFactor`
## - Logs ignored `extensionsUsed` as `Severity.info` and rejects unsupported
##   `extensionsRequired` with `CAP001` (`Severity.error`)
## - Preserves source SHA-256 digest and license metadata (`asset.copyright`)

import std/[base64, endians, json, math, strutils]
import ../../contracts/v1
import ../math/api as mathApi
import ./geometry
import ./rig

type
  GltfMaterial* = object
    name*: string
    baseColorFactor*: Vec4 ## linear RGBA
    metallicFactor*: float32
    roughnessFactor*: float32
    emissiveFactor*: Vec3

  GltfNode* = object
    name*: string
    meshIndex*: int32   ## -1 for transform-only group node
    parentIndex*: int32 ## -1 for root node
    children*: seq[int32]
    translation*: Vec3
    rotation*: Quat     ## (x, y, z, w)
    scale*: Vec3
    useMatrix*: bool
    localMatrix*: Affine[Local, World]

  GltfAsset* = object
    generator*: string
    license*: string
    sourceDigest*: string
    extensionsUsed*: seq[string]
    extensionsRequired*: seq[string]
    meshes*: seq[TriangleMesh]
    materials*: seq[GltfMaterial]
    nodes*: seq[GltfNode]
    rootNodes*: seq[int32]

const
  CompTypeUnsignedShort = 5123
  CompTypeUnsignedInt   = 5125
  CompTypeFloat         = 5126
  TargetArrayBuffer     = 34962
  TargetElementArray    = 34963
  DataUriPrefixOctet    = "data:application/octet-stream;base64,"
  DataUriPrefixGltf     = "data:application/gltf-buffer;base64,"

# ---------------------------------------------------------------------------
# Little-endian binary encoding helpers
# ---------------------------------------------------------------------------

proc appendF32LE(buf: var seq[byte], v: float32) {.inline.} =
  var bits = cast[uint32](v)
  var le: array[4, byte]
  littleEndian32(addr le[0], addr bits)
  buf.add le[0]; buf.add le[1]; buf.add le[2]; buf.add le[3]

proc appendU32LE(buf: var seq[byte], v: uint32) {.inline.} =
  var tmp = v
  var le: array[4, byte]
  littleEndian32(addr le[0], addr tmp)
  buf.add le[0]; buf.add le[1]; buf.add le[2]; buf.add le[3]

proc pad4(buf: var seq[byte]) {.inline.} =
  while (buf.len and 3) != 0:
    buf.add 0'u8

func readF32LE(buf: openArray[byte], offset: int): float32 {.inline.} =
  var bits: uint32
  littleEndian32(addr bits, unsafeAddr buf[offset])
  cast[float32](bits)

func readU32LE(buf: openArray[byte], offset: int): uint32 {.inline.} =
  var v: uint32
  littleEndian32(addr v, unsafeAddr buf[offset])
  v

func readU16LE(buf: openArray[byte], offset: int): uint16 {.inline.} =
  var v: uint16
  littleEndian16(addr v, unsafeAddr buf[offset])
  v

func gltfIssue(
    code, message, hint: string,
    path: string = "",
    subject: Id = Id(""),
    severity: Severity = Severity.error
): Issue {.inline.} =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: "read",
    severity: severity,
    subject: subject,
    source: Span(path: path, line: 0, column: 0),
    tick: Tick(-1),
  )

# ---------------------------------------------------------------------------
# Node local & world transform evaluation
# ---------------------------------------------------------------------------

func nodeLocalTransform*(node: GltfNode): Affine[Local, World] =
  if node.useMatrix:
    node.localMatrix
  else:
    composeTrs[Local, World](node.translation, node.rotation, node.scale)

proc evalGltfWorldTransforms*(asset: GltfAsset): Report[seq[Affine[Local, World]]] =
  ## Evaluate composed world transforms for every node in `asset.nodes`.
  let n = asset.nodes.len
  var state = newSeq[uint8](n) # 0=unvisited, 1=visiting, 2=done
  var worlds = newSeq[Affine[Local, World]](n)

  proc visit(idx: int32): seq[Issue] =
    if state[idx] == 2'u8: return @[]
    if state[idx] == 1'u8:
      return @[gltfIssue("BIND001", "Cycle detected in glTF node hierarchy at node " & $idx & ".", "Break parent-child cycle.")]
    state[idx] = 1'u8
    let node = asset.nodes[idx]
    let localXf = nodeLocalTransform(node)
    if not mathApi.isFinite(localXf):
      return @[gltfIssue("MATH001", "Node '" & node.name & "' has nonfinite transform.", "Ensure finite TRS/matrix values.", subject = Id(node.name))]
    if node.parentIndex < 0:
      worlds[idx] = localXf
    else:
      if node.parentIndex >= int32(n):
        return @[gltfIssue("REF001", "Node '" & node.name & "' has invalid parentIndex " & $node.parentIndex & ".", "Check node hierarchy indices.")]
      let pIssues = visit(node.parentIndex)
      if pIssues.len > 0: return pIssues
      let locAsLocal = Affine[Local, Local](cols: localXf.cols)
      worlds[idx] = mathApi.compose(worlds[node.parentIndex], locAsLocal)
    state[idx] = 2'u8
    @[]

  for i in 0 ..< n:
    let iss = visit(int32(i))
    if iss.len > 0:
      return Report[seq[Affine[Local, World]]](issues: iss)
  mathApi.okReport(worlds)

# ---------------------------------------------------------------------------
# glTF 2.0 JSON Exporter (embedded base64 buffer)
# ---------------------------------------------------------------------------

proc exportGltfJson*(asset: GltfAsset): Report[string] =
  ## Export `GltfAsset` to self-contained glTF 2.0 JSON with embedded base64 buffer.
  for mi, m in asset.meshes:
    let issues = validateMesh(m)
    if issues.len > 0:
      return Report[string](issues: issues)

  var binBuf = newSeq[byte]()
  var bufferViews = newJArray()
  var accessors = newJArray()

  proc addViewAndAccessor(
      byteOffset, byteLen, target, compType, count: int,
      accType: string,
      minArr: seq[float32] = @[],
      maxArr: seq[float32] = @[]
  ): int =
    let bvIdx = bufferViews.len
    var bv = %*{
      "buffer": 0,
      "byteOffset": byteOffset,
      "byteLength": byteLen,
    }
    if target != 0:
      bv["target"] = %target
    bufferViews.add bv

    let accIdx = accessors.len
    var acc = %*{
      "bufferView": bvIdx,
      "componentType": compType,
      "count": count,
      "type": accType,
    }
    if minArr.len > 0 and maxArr.len > 0:
      var jMin = newJArray()
      var jMax = newJArray()
      for x in minArr: jMin.add(%float64(x))
      for x in maxArr: jMax.add(%float64(x))
      acc["min"] = jMin
      acc["max"] = jMax
    accessors.add acc
    accIdx

  var jMeshes = newJArray()
  for m in asset.meshes:
    let vCount = m.positions.len
    # POSITION
    binBuf.pad4()
    let posOff = binBuf.len
    for p in m.positions:
      binBuf.appendF32LE(p[0]); binBuf.appendF32LE(p[1]); binBuf.appendF32LE(p[2])
    let posAcc = addViewAndAccessor(
      posOff, vCount * 12, TargetArrayBuffer, CompTypeFloat, vCount, "VEC3",
      @[m.bounds.minB[0], m.bounds.minB[1], m.bounds.minB[2]],
      @[m.bounds.maxB[0], m.bounds.maxB[1], m.bounds.maxB[2]],
    )

    # NORMAL
    binBuf.pad4()
    let nrmOff = binBuf.len
    for n in m.normals:
      binBuf.appendF32LE(n[0]); binBuf.appendF32LE(n[1]); binBuf.appendF32LE(n[2])
    let nrmAcc = addViewAndAccessor(nrmOff, vCount * 12, TargetArrayBuffer, CompTypeFloat, vCount, "VEC3")

    # TANGENT
    binBuf.pad4()
    let tanOff = binBuf.len
    for t in m.tangents:
      binBuf.appendF32LE(t[0]); binBuf.appendF32LE(t[1]); binBuf.appendF32LE(t[2]); binBuf.appendF32LE(t[3])
    let tanAcc = addViewAndAccessor(tanOff, vCount * 16, TargetArrayBuffer, CompTypeFloat, vCount, "VEC4")

    # TEXCOORD_0
    binBuf.pad4()
    let uvOff = binBuf.len
    for uv in m.uvs:
      binBuf.appendF32LE(uv[0]); binBuf.appendF32LE(uv[1])
    let uvAcc = addViewAndAccessor(uvOff, vCount * 8, TargetArrayBuffer, CompTypeFloat, vCount, "VEC2")

    var prims = newJArray()
    let subList =
      if m.submeshes.len > 0: m.submeshes
      else: @[Submesh(id: Id(string(m.id) & "_prim0"), indexOffset: 0, indexCount: int32(m.indices.len), materialIndex: -1)]

    for sm in subList:
      binBuf.pad4()
      let idxOff = binBuf.len
      for k in int(sm.indexOffset) ..< int(sm.indexOffset + sm.indexCount):
        binBuf.appendU32LE(m.indices[k])
      let idxAcc = addViewAndAccessor(idxOff, int(sm.indexCount) * 4, TargetElementArray, CompTypeUnsignedInt, int(sm.indexCount), "SCALAR")
      var prim = %*{
        "attributes": {
          "POSITION": posAcc,
          "NORMAL": nrmAcc,
          "TANGENT": tanAcc,
          "TEXCOORD_0": uvAcc,
        },
        "indices": idxAcc,
        "mode": 4,
        "extras": {
          "submeshId": string(sm.id),
        },
      }
      if sm.materialIndex >= 0 and int(sm.materialIndex) < asset.materials.len:
        prim["material"] = %int(sm.materialIndex)
      prims.add prim

    var jMesh = %*{
      "name": string(m.id),
      "primitives": prims,
    }
    if m.provenance.license.len > 0 or m.provenance.sourceDigest.len > 0:
      jMesh["extras"] = %*{
        "license": m.provenance.license,
        "sourceDigest": m.provenance.sourceDigest,
      }
    jMeshes.add jMesh

  var jMats = newJArray()
  for mat in asset.materials:
    jMats.add %*{
      "name": mat.name,
      "pbrMetallicRoughness": {
        "baseColorFactor": [
          float64(mat.baseColorFactor[0]),
          float64(mat.baseColorFactor[1]),
          float64(mat.baseColorFactor[2]),
          float64(mat.baseColorFactor[3]),
        ],
        "metallicFactor": float64(mat.metallicFactor),
        "roughnessFactor": float64(mat.roughnessFactor),
      },
      "emissiveFactor": [
        float64(mat.emissiveFactor[0]),
        float64(mat.emissiveFactor[1]),
        float64(mat.emissiveFactor[2]),
      ],
    }

  var jNodes = newJArray()
  for node in asset.nodes:
    var jn = %*{"name": node.name}
    if node.meshIndex >= 0:
      jn["mesh"] = %int(node.meshIndex)
    if node.children.len > 0:
      var jCh = newJArray()
      for c in node.children: jCh.add(%int(c))
      jn["children"] = jCh
    if node.useMatrix:
      var jMat = newJArray()
      for col in 0..3:
        for row in 0..3:
          jMat.add(%float64(node.localMatrix.cols[col][row]))
      jn["matrix"] = jMat
    else:
      jn["translation"] = %*[float64(node.translation[0]), float64(node.translation[1]), float64(node.translation[2])]
      jn["rotation"] = %*[float64(node.rotation.x), float64(node.rotation.y), float64(node.rotation.z), float64(node.rotation.w)]
      jn["scale"] = %*[float64(node.scale[0]), float64(node.scale[1]), float64(node.scale[2])]
    jNodes.add jn

  var jRoots = newJArray()
  if asset.rootNodes.len > 0:
    for r in asset.rootNodes: jRoots.add(%int(r))
  else:
    for i, node in asset.nodes:
      if node.parentIndex < 0: jRoots.add(%i)

  let b64 = encode(binBuf)
  var root = %*{
    "asset": {
      "version": "2.0",
      "generator": (if asset.generator.len > 0: asset.generator else: "nim_animation.mesh.gltf"),
      "copyright": (if asset.license.len > 0: asset.license else: "CC0-1.0"),
    },
    "scene": 0,
    "scenes": [{"nodes": jRoots}],
    "nodes": jNodes,
    "meshes": jMeshes,
    "materials": jMats,
    "buffers": [{
      "byteLength": binBuf.len,
      "uri": DataUriPrefixOctet & b64,
    }],
    "bufferViews": bufferViews,
    "accessors": accessors,
  }

  if asset.extensionsUsed.len > 0:
    var jExtU = newJArray()
    for e in asset.extensionsUsed: jExtU.add(%e)
    root["extensionsUsed"] = jExtU
  if asset.extensionsRequired.len > 0:
    var jExtR = newJArray()
    for e in asset.extensionsRequired: jExtR.add(%e)
    root["extensionsRequired"] = jExtR

  mathApi.okReport(pretty(root, indent = 2))

# ---------------------------------------------------------------------------
# glTF 2.0 JSON Importer
# ---------------------------------------------------------------------------

proc decodeBufferUri(uri: string, expectedLen: int, path: string): Report[seq[byte]] =
  var payload = ""
  if uri.startsWith(DataUriPrefixOctet):
    payload = uri[DataUriPrefixOctet.len .. ^1]
  elif uri.startsWith(DataUriPrefixGltf):
    payload = uri[DataUriPrefixGltf.len .. ^1]
  else:
    return mathApi.failReport[seq[byte]](gltfIssue(
      "CAP001",
      "Unsupported glTF buffer URI (only embedded base64 data URIs are supported in G5 subset).",
      "Embed buffer bytes via data:application/octet-stream;base64,...",
      path = path,
    ))
  try:
    let decoded = decode(payload)
    if decoded.len < expectedLen:
      return mathApi.failReport[seq[byte]](gltfIssue(
        "READ001",
        "Decoded glTF buffer length (" & $decoded.len & ") < declared byteLength (" & $expectedLen & ").",
        "Check base64 buffer encoding and byteLength.",
        path = path,
      ))
    var bytes = newSeq[byte](decoded.len)
    for i in 0 ..< decoded.len:
      bytes[i] = byte(decoded[i])
    mathApi.okReport(bytes)
  except CatchableError as e:
    mathApi.failReport[seq[byte]](gltfIssue(
      "READ001",
      "Failed to base64-decode glTF buffer: " & e.msg,
      "Provide valid base64 payload in buffer.uri.",
      path = path,
    ))

proc jsonToFloat32(n: JsonNode): float32 =
  case n.kind
  of JFloat: float32(n.getFloat())
  of JInt: float32(n.getBiggestInt())
  else: NaN.float32

proc readAccessorBytes(
    root: JsonNode,
    buffers: seq[seq[byte]],
    accIdx: int,
    expectedType: string,
    path: string
): Report[tuple[bufIdx, offset, stride, count, compType: int]] =
  let accs = root["accessors"]
  let bvs = root["bufferViews"]
  if accIdx < 0 or accIdx >= accs.len:
    return mathApi.failReport[tuple[bufIdx, offset, stride, count, compType: int]](
      gltfIssue("READ001", "Accessor index " & $accIdx & " out of range.", "Check accessor references.", path = path)
    )
  let acc = accs[accIdx]
  let accType = acc.getOrDefault("type").getStr("")
  if accType != expectedType:
    return mathApi.failReport[tuple[bufIdx, offset, stride, count, compType: int]](
      gltfIssue("READ001", "Accessor " & $accIdx & " has type '" & accType & "', expected '" & expectedType & "'.", "Fix accessor type.", path = path)
    )
  let compType = acc.getOrDefault("componentType").getInt(-1)
  let count = acc.getOrDefault("count").getInt(-1)
  let bvIdx = acc.getOrDefault("bufferView").getInt(-1)
  let accByteOff = acc.getOrDefault("byteOffset").getInt(0)
  if count <= 0 or bvIdx < 0 or bvIdx >= bvs.len or accByteOff < 0:
    return mathApi.failReport[tuple[bufIdx, offset, stride, count, compType: int]](
      gltfIssue("READ001", "Accessor " & $accIdx & " has invalid count, bufferView, or byteOffset.", "Check accessor metadata.", path = path)
    )
  let bv = bvs[bvIdx]
  let bufIdx = bv.getOrDefault("buffer").getInt(-1)
  let bvOff = bv.getOrDefault("byteOffset").getInt(0)
  let bvLen = bv.getOrDefault("byteLength").getInt(-1)
  if bufIdx < 0 or bufIdx >= buffers.len or bvOff < 0 or bvLen <= 0:
    return mathApi.failReport[tuple[bufIdx, offset, stride, count, compType: int]](
      gltfIssue("READ001", "BufferView " & $bvIdx & " has invalid buffer/offset/length.", "Check bufferView metadata.", path = path)
    )

  let elemBytes =
    case expectedType
    of "SCALAR": (if compType == CompTypeUnsignedShort: 2 else: 4)
    of "VEC2": 8
    of "VEC3": 12
    of "VEC4": 16
    else: 4
  let stride = bv.getOrDefault("byteStride").getInt(elemBytes)
  if stride < elemBytes:
    return mathApi.failReport[tuple[bufIdx, offset, stride, count, compType: int]](
      gltfIssue("READ001", "BufferView " & $bvIdx & " byteStride < element size.", "Fix byteStride.", path = path)
    )
  let totalStart = bvOff + accByteOff
  let totalEnd = totalStart + (count - 1) * stride + elemBytes
  if totalEnd > bvOff + bvLen or totalEnd > buffers[bufIdx].len:
    return mathApi.failReport[tuple[bufIdx, offset, stride, count, compType: int]](
      gltfIssue("READ001", "Accessor " & $accIdx & " overruns bufferView/buffer bounds.", "Verify accessor count and byteLength.", path = path)
    )
  mathApi.okReport((bufIdx, totalStart, stride, count, compType))

proc importGltfJson*(jsonText: string, path: string = ""): Report[GltfAsset] =
  ## Import a glTF 2.0 JSON asset (embedded base64 buffer), preserving source SHA-256
  ## digest & license, logging ignored `extensionsUsed` as info, and rejecting
  ## unsupported `extensionsRequired` with `CAP001`.
  var infoIssues: seq[Issue] = @[]
  let digest = sha256Hex(jsonText)

  var root: JsonNode
  try:
    root = parseJson(jsonText)
  except CatchableError as e:
    return mathApi.failReport[GltfAsset](gltfIssue(
      "READ001", "Malformed glTF JSON: " & e.msg, "Provide valid UTF-8 glTF 2.0 JSON.", path = path
    ))

  if root.kind != JObject or not root.hasKey("asset") or root["asset"].kind != JObject:
    return mathApi.failReport[GltfAsset](gltfIssue(
      "READ001", "Missing required 'asset' object in glTF.", "Include {\"asset\": {\"version\": \"2.0\"}}.", path = path
    ))

  let assetNode = root["asset"]
  let version = assetNode.getOrDefault("version").getStr("")
  if not version.startsWith("2."):
    return mathApi.failReport[GltfAsset](gltfIssue(
      "READ001", "Unsupported glTF version '" & version & "' (expected 2.x).", "Export asset as glTF 2.0.", path = path
    ))

  var outAsset = GltfAsset(
    generator: assetNode.getOrDefault("generator").getStr(""),
    license: assetNode.getOrDefault("copyright").getStr("unknown"),
    sourceDigest: digest,
  )

  # Log ignored extensionsUsed as info (SPEC §13)
  if root.hasKey("extensionsUsed") and root["extensionsUsed"].kind == JArray:
    for extNode in root["extensionsUsed"]:
      let extName = extNode.getStr("")
      outAsset.extensionsUsed.add extName
      infoIssues.add gltfIssue(
        "CAP001",
        "Ignored optional glTF extension '" & extName & "'.",
        "Extension is optional; geometry and core PBR parameters imported normally.",
        path = path,
        severity = Severity.info,
      )

  # Reject unsupported extensionsRequired with CAP001 (SPEC §13)
  if root.hasKey("extensionsRequired") and root["extensionsRequired"].kind == JArray:
    for extNode in root["extensionsRequired"]:
      let extName = extNode.getStr("")
      outAsset.extensionsRequired.add extName
      infoIssues.add gltfIssue(
        "CAP001",
        "Unsupported required glTF extension '" & extName & "'.",
        "Re-export without required extension '" & extName & "' or add explicit importer support.",
        path = path,
        severity = Severity.error,
      )
    if outAsset.extensionsRequired.len > 0:
      return Report[GltfAsset](issues: infoIssues)

  # Decode buffers
  var buffers: seq[seq[byte]] = @[]
  if root.hasKey("buffers") and root["buffers"].kind == JArray:
    for bNode in root["buffers"]:
      let byteLen = bNode.getOrDefault("byteLength").getInt(-1)
      let uri = bNode.getOrDefault("uri").getStr("")
      if byteLen < 0:
        return mathApi.failReport[GltfAsset](gltfIssue("READ001", "glTF buffer missing valid byteLength.", "Specify byteLength >= 0.", path = path))
      let decRep = decodeBufferUri(uri, byteLen, path)
      if mathApi.hasErrors(decRep):
        return Report[GltfAsset](issues: decRep.issues)
      buffers.add decRep.value

  # Decode materials
  if root.hasKey("materials") and root["materials"].kind == JArray:
    for mi, mNode in root["materials"].getElems():
      var mat = GltfMaterial(
        name: mNode.getOrDefault("name").getStr("material_" & $mi),
        baseColorFactor: [1.0'f32, 1.0'f32, 1.0'f32, 1.0'f32],
        metallicFactor: 1.0'f32,
        roughnessFactor: 1.0'f32,
        emissiveFactor: [0.0'f32, 0.0'f32, 0.0'f32],
      )
      if mNode.hasKey("pbrMetallicRoughness") and mNode["pbrMetallicRoughness"].kind == JObject:
        let pbr = mNode["pbrMetallicRoughness"]
        if pbr.hasKey("baseColorFactor") and pbr["baseColorFactor"].kind == JArray and pbr["baseColorFactor"].len == 4:
          for k in 0..3: mat.baseColorFactor[k] = jsonToFloat32(pbr["baseColorFactor"][k])
        if pbr.hasKey("metallicFactor"):
          mat.metallicFactor = jsonToFloat32(pbr["metallicFactor"])
        if pbr.hasKey("roughnessFactor"):
          mat.roughnessFactor = jsonToFloat32(pbr["roughnessFactor"])
      if mNode.hasKey("emissiveFactor") and mNode["emissiveFactor"].kind == JArray and mNode["emissiveFactor"].len == 3:
        for k in 0..2: mat.emissiveFactor[k] = jsonToFloat32(mNode["emissiveFactor"][k])
      outAsset.materials.add mat

  # Decode meshes
  if root.hasKey("meshes") and root["meshes"].kind == JArray:
    if not root.hasKey("accessors") or not root.hasKey("bufferViews"):
      return mathApi.failReport[GltfAsset](gltfIssue("READ001", "glTF meshes present without accessors/bufferViews.", "Include bufferViews and accessors.", path = path))

    for mi, mNode in root["meshes"].getElems():
      let mName = mNode.getOrDefault("name").getStr("mesh_" & $mi)
      var meshLic = outAsset.license
      if mNode.hasKey("extras") and mNode["extras"].kind == JObject:
        let el = mNode["extras"].getOrDefault("license").getStr("")
        if el.len > 0: meshLic = el

      var mesh = TriangleMesh(
        id: Id(mName),
        provenance: MeshProvenance(
          sourceDigest: digest,
          license: meshLic,
          generator: "nim_animation.mesh.gltf.import",
        ),
      )

      let prims = mNode.getOrDefault("primitives")
      if prims.isNil or prims.kind != JArray or prims.len == 0:
        return mathApi.failReport[GltfAsset](gltfIssue("READ001", "Mesh '" & mName & "' has no primitives.", "Add at least one triangle primitive.", path = path, subject = Id(mName)))

      var loadedKey = (-1, -1, -1, -1)
      var currentVertBase = 0'u32

      for pi, pNode in prims.getElems():
        let mode = pNode.getOrDefault("mode").getInt(4)
        if mode != 4:
          return mathApi.failReport[GltfAsset](gltfIssue("CAP001", "Unsupported primitive mode " & $mode & " (only TRIANGLES=4 supported).", "Triangulate mesh primitives before export.", path = path, subject = Id(mName)))
        let attrs = pNode.getOrDefault("attributes")
        if attrs.isNil or attrs.kind != JObject or not attrs.hasKey("POSITION"):
          return mathApi.failReport[GltfAsset](gltfIssue("READ001", "Primitive missing POSITION attribute.", "Include POSITION attribute.", path = path, subject = Id(mName)))

        let posAcc = attrs["POSITION"].getInt(-1)
        let nrmAcc = if attrs.hasKey("NORMAL"): attrs["NORMAL"].getInt(-1) else: -1
        let tanAcc = if attrs.hasKey("TANGENT"): attrs["TANGENT"].getInt(-1) else: -1
        let uvAcc  = if attrs.hasKey("TEXCOORD_0"): attrs["TEXCOORD_0"].getInt(-1) else: -1
        let key = (posAcc, nrmAcc, tanAcc, uvAcc)

        var vertBase = currentVertBase
        if key != loadedKey:
          vertBase = uint32(mesh.positions.len)
          currentVertBase = vertBase
          loadedKey = key

          let posInfo = readAccessorBytes(root, buffers, posAcc, "VEC3", path)
          if mathApi.hasErrors(posInfo): return Report[GltfAsset](issues: posInfo.issues)
          let pMeta = posInfo.value
          if pMeta.compType != CompTypeFloat:
            return mathApi.failReport[GltfAsset](gltfIssue("READ001", "POSITION must use float32.", "Use componentType 5126.", path = path))
          for v in 0 ..< pMeta.count:
            let off = pMeta.offset + v * pMeta.stride
            mesh.positions.add [
              readF32LE(buffers[pMeta.bufIdx], off),
              readF32LE(buffers[pMeta.bufIdx], off + 4),
              readF32LE(buffers[pMeta.bufIdx], off + 8),
            ]

          if nrmAcc >= 0:
            let nInfo = readAccessorBytes(root, buffers, nrmAcc, "VEC3", path)
            if mathApi.hasErrors(nInfo): return Report[GltfAsset](issues: nInfo.issues)
            let nm = nInfo.value
            for v in 0 ..< nm.count:
              let off = nm.offset + v * nm.stride
              mesh.normals.add [
                readF32LE(buffers[nm.bufIdx], off),
                readF32LE(buffers[nm.bufIdx], off + 4),
                readF32LE(buffers[nm.bufIdx], off + 8),
              ]
          else:
            for _ in 0 ..< pMeta.count: mesh.normals.add [0.0'f32, 1.0'f32, 0.0'f32]

          if tanAcc >= 0:
            let tInfo = readAccessorBytes(root, buffers, tanAcc, "VEC4", path)
            if mathApi.hasErrors(tInfo): return Report[GltfAsset](issues: tInfo.issues)
            let tm = tInfo.value
            for v in 0 ..< tm.count:
              let off = tm.offset + v * tm.stride
              mesh.tangents.add [
                readF32LE(buffers[tm.bufIdx], off),
                readF32LE(buffers[tm.bufIdx], off + 4),
                readF32LE(buffers[tm.bufIdx], off + 8),
                readF32LE(buffers[tm.bufIdx], off + 12),
              ]
          else:
            for _ in 0 ..< pMeta.count: mesh.tangents.add [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32]

          if uvAcc >= 0:
            let uInfo = readAccessorBytes(root, buffers, uvAcc, "VEC2", path)
            if mathApi.hasErrors(uInfo): return Report[GltfAsset](issues: uInfo.issues)
            let um = uInfo.value
            for v in 0 ..< um.count:
              let off = um.offset + v * um.stride
              mesh.uvs.add [
                readF32LE(buffers[um.bufIdx], off),
                readF32LE(buffers[um.bufIdx], off + 4),
              ]
          else:
            for _ in 0 ..< pMeta.count: mesh.uvs.add [0.0'f32, 0.0'f32]

        let idxStart = int32(mesh.indices.len)
        if not pNode.hasKey("indices"):
          return mathApi.failReport[GltfAsset](gltfIssue("READ001", "Primitive missing indices accessor.", "Provide indexed triangle primitives.", path = path, subject = Id(mName)))
        let idxAcc = pNode["indices"].getInt(-1)
        let iInfo = readAccessorBytes(root, buffers, idxAcc, "SCALAR", path)
        if mathApi.hasErrors(iInfo): return Report[GltfAsset](issues: iInfo.issues)
        let im = iInfo.value
        for k in 0 ..< im.count:
          let off = im.offset + k * im.stride
          let rawIdx =
            if im.compType == CompTypeUnsignedInt: readU32LE(buffers[im.bufIdx], off)
            elif im.compType == CompTypeUnsignedShort: uint32(readU16LE(buffers[im.bufIdx], off))
            else:
              return mathApi.failReport[GltfAsset](gltfIssue("READ001", "Unsupported index componentType " & $im.compType & ".", "Use UNSIGNED_SHORT or UNSIGNED_INT.", path = path))
          mesh.indices.add(vertBase + rawIdx)

        var subId = mName & "_prim" & $pi
        if pNode.hasKey("extras") and pNode["extras"].kind == JObject:
          let sid = pNode["extras"].getOrDefault("submeshId").getStr("")
          if sid.len > 0: subId = sid
        let matIdx = int32(pNode.getOrDefault("material").getInt(-1))
        mesh.submeshes.add Submesh(
          id: Id(subId),
          indexOffset: idxStart,
          indexCount: int32(im.count),
          materialIndex: matIdx,
        )

      mesh.bounds = computeBounds(mesh.positions)
      let valIssues = validateMesh(mesh)
      if valIssues.len > 0:
        return Report[GltfAsset](issues: infoIssues & valIssues)
      outAsset.meshes.add mesh

  # Decode nodes & parent links
  if root.hasKey("nodes") and root["nodes"].kind == JArray:
    let nodeElems = root["nodes"].getElems()
    outAsset.nodes = newSeq[GltfNode](nodeElems.len)
    for ni, nNode in nodeElems:
      var gn = GltfNode(
        name: nNode.getOrDefault("name").getStr("node_" & $ni),
        meshIndex: int32(nNode.getOrDefault("mesh").getInt(-1)),
        parentIndex: -1'i32,
        translation: [0.0'f32, 0.0'f32, 0.0'f32],
        rotation: quatIdentity(),
        scale: [1.0'f32, 1.0'f32, 1.0'f32],
        useMatrix: false,
      )
      if gn.meshIndex >= int32(outAsset.meshes.len) or gn.meshIndex < -1:
        return mathApi.failReport[GltfAsset](gltfIssue("REF001", "Node '" & gn.name & "' references invalid mesh index " & $gn.meshIndex & ".", "Check node.mesh indices.", path = path))
      if nNode.hasKey("matrix") and nNode["matrix"].kind == JArray and nNode["matrix"].len == 16:
        gn.useMatrix = true
        for col in 0..3:
          for row in 0..3:
            gn.localMatrix.cols[col][row] = jsonToFloat32(nNode["matrix"][col * 4 + row])
      else:
        if nNode.hasKey("translation") and nNode["translation"].kind == JArray and nNode["translation"].len == 3:
          for k in 0..2: gn.translation[k] = jsonToFloat32(nNode["translation"][k])
        if nNode.hasKey("rotation") and nNode["rotation"].kind == JArray and nNode["rotation"].len == 4:
          gn.rotation = Quat(
            x: jsonToFloat32(nNode["rotation"][0]),
            y: jsonToFloat32(nNode["rotation"][1]),
            z: jsonToFloat32(nNode["rotation"][2]),
            w: jsonToFloat32(nNode["rotation"][3]),
          )
        if nNode.hasKey("scale") and nNode["scale"].kind == JArray and nNode["scale"].len == 3:
          for k in 0..2: gn.scale[k] = jsonToFloat32(nNode["scale"][k])
      if nNode.hasKey("children") and nNode["children"].kind == JArray:
        for ch in nNode["children"]:
          gn.children.add int32(ch.getInt(-1))
      outAsset.nodes[ni] = gn

    for ni in 0 ..< outAsset.nodes.len:
      for chIdx in outAsset.nodes[ni].children:
        if chIdx < 0 or chIdx >= int32(outAsset.nodes.len):
          return mathApi.failReport[GltfAsset](gltfIssue("REF001", "Node " & $ni & " has invalid child index " & $chIdx & ".", "Check node.children.", path = path))
        outAsset.nodes[chIdx].parentIndex = int32(ni)

    if root.hasKey("scenes") and root["scenes"].kind == JArray and root["scenes"].len > 0:
      let sIdx = root.getOrDefault("scene").getInt(0)
      if sIdx >= 0 and sIdx < root["scenes"].len and root["scenes"][sIdx].hasKey("nodes"):
        for rn in root["scenes"][sIdx]["nodes"]:
          outAsset.rootNodes.add int32(rn.getInt(-1))
    else:
      for ni, gn in outAsset.nodes:
        if gn.parentIndex < 0: outAsset.rootNodes.add int32(ni)

    let xfCheck = evalGltfWorldTransforms(outAsset)
    if mathApi.hasErrors(xfCheck):
      return Report[GltfAsset](issues: infoIssues & xfCheck.issues)

  Report[GltfAsset](value: outAsset, issues: infoIssues)
