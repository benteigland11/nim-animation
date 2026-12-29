## Independent layout reflection validation (LAYOUT001) and glslangValidator
## reflection parsing. No OpenGL link dependencies.

import std/[os, osproc, strutils, tables]
import ../../contracts/v1
import ./types

func layoutIssue(subject, message, hint: string): Issue =
  Issue(
    code: "LAYOUT001",
    message: message,
    hint: hint,
    stage: "layout",
    severity: Severity.error,
    subject: Id(subject),
    source: Span(path: "", line: 0'i32, column: 0'i32),
    tick: Tick(-1)
  )

func normalizeReflectedFieldName(rawName, blockName: string, isArray: bool): string =
  ## OpenGL and glslang may qualify UBO member names as "Scene.lights[0]" or
  ## "Scene.lights" or "lights[0]". Strip only the exact "<BlockName>." prefix
  ## and optional trailing "[0]" for arrays while keeping mismatches intact.
  result = rawName
  let prefix = blockName & "."
  if result.startsWith(prefix):
    result = result[prefix.len .. ^1]
  if isArray and result.endsWith("[0]"):
    result = result[0 ..< result.len - 3]

func validateReflectedLayout*(expected: BlockLayout, reflected: ReflectedBlock): seq[Issue] =
  ## Independently validate reflected block metadata (name, binding, block size,
  ## field names, offsets, scalar width, components/type, array count, and array
  ## stride) against expected BlockLayout. Returns LAYOUT001 issues on any mismatch.
  result = @[]

  if reflected.name != expected.name:
    result.add(layoutIssue(
      expected.name,
      "Reflected block name mismatch: expected '" & expected.name &
        "', actual '" & reflected.name & "'.",
      "Match the GLSL uniform block name to the descriptor name before dispatch."
    ))

  if reflected.binding >= 0 and reflected.binding != expected.binding:
    result.add(layoutIssue(
      expected.name,
      "Block '" & expected.name & "' binding mismatch: expected " &
        $expected.binding & ", actual " & $reflected.binding & ".",
      "Check layout(binding = ...) on the GLSL interface block."
    ))

  if reflected.size != expected.totalSize:
    result.add(layoutIssue(
      expected.name,
      "Block '" & expected.name & "' total size mismatch: expected " &
        $expected.totalSize & " bytes, actual " & $reflected.size & " bytes.",
      "Verify std140 block padding and member declarations against the host descriptor."
    ))

  # Map normalized reflected field names -> reflected entries.
  var byName = initTable[string, ReflectedField]()
  var rawNames: seq[string] = @[]
  for rf in reflected.fields:
    let norm = normalizeReflectedFieldName(rf.name, expected.name, rf.arrayCount > 1 or rf.name.endsWith("[0]"))
    byName[norm] = rf
    rawNames.add(norm)

  if reflected.fields.len != expected.fields.len:
    result.add(layoutIssue(
      expected.name,
      "Block '" & expected.name & "' active field count mismatch: expected " &
        $expected.fields.len & ", actual " & $reflected.fields.len & ".",
      "Ensure every field in the descriptor is declared and read in the sentinel shader so it is not optimized away."
    ))

  for ef in expected.fields:
    let fieldSubj = expected.name & "." & ef.name
    if not byName.hasKey(ef.name):
      result.add(layoutIssue(
        fieldSubj,
        "Field '" & fieldSubj & "' missing from reflected layout (reflected fields: " &
          rawNames.join(", ") & ").",
        "Verify the field name matches the descriptor and is referenced in the shader."
      ))
      continue

    let rf = byName[ef.name]

    if rf.offset != ef.offset:
      result.add(layoutIssue(
        fieldSubj,
        "Field '" & fieldSubj & "' offset mismatch: expected " & $ef.offset &
          ", actual " & $rf.offset & ".",
        "Align host packing offset to the reflected std140 offset before dispatch."
      ))

    if rf.scalarWidth != ef.scalarWidth:
      result.add(layoutIssue(
        fieldSubj,
        "Field '" & fieldSubj & "' scalar width mismatch: expected " & $ef.scalarWidth &
          " bytes, actual " & $rf.scalarWidth & " bytes.",
        "Use 32-bit IEEE float scalars for GLSL float/vec members."
      ))

    if rf.components != ef.components or (rf.glType != 0'u32 and rf.glType != ef.glType):
      result.add(layoutIssue(
        fieldSubj,
        "Field '" & fieldSubj & "' type/components mismatch: expected " &
          glslTypeName(ef.kind) & " (" & $ef.components & " components, glType 0x" &
          toHex(ef.glType, 4) & "), actual " & $rf.components &
          " components (glType 0x" & toHex(rf.glType, 4) & ").",
        "Match GLSL field vector/scalar type with the host field descriptor."
      ))

    if rf.arrayCount != ef.arrayCount:
      result.add(layoutIssue(
        fieldSubj,
        "Field '" & fieldSubj & "' array count mismatch: expected " & $ef.arrayCount &
          ", actual " & $rf.arrayCount & ".",
        "Match the GLSL array length with the host descriptor count."
      ))

    let normalizedActualStride = if rf.arrayStride < 0: 0'i32 else: rf.arrayStride
    if ef.isArray:
      if normalizedActualStride != ef.arrayStride:
        result.add(layoutIssue(
          fieldSubj,
          "Field '" & fieldSubj & "' array stride mismatch: expected " & $ef.arrayStride &
            ", actual " & $normalizedActualStride & ".",
          "Enforce std140 16-byte array stride alignment before submitting scene work."
        ))
    else:
      if normalizedActualStride != 0'i32:
        result.add(layoutIssue(
          fieldSubj,
          "Non-array field '" & fieldSubj & "' unexpected array stride: expected 0, actual " &
            $normalizedActualStride & ".",
          "Ensure non-array fields do not carry an array stride."
        ))

  # Report any unexpected extra fields present in reflection.
  for name in rawNames:
    var found = false
    for ef in expected.fields:
      if ef.name == name:
        found = true
        break
    if not found:
      result.add(layoutIssue(
        expected.name & "." & name,
        "Unexpected reflected field '" & expected.name & "." & name &
          "' not present in expected descriptor.",
        "Remove or register the extra GLSL uniform block member in the descriptor."
      ))

# Descriptor / layout mutation helpers for adversarial LAYOUT001 tests.
func mutateFieldOffset*(layout: BlockLayout, fieldName: string, newOffset: int32): BlockLayout =
  result = layout
  for i in 0 ..< result.fields.len:
    if result.fields[i].name == fieldName:
      result.fields[i].offset = newOffset

func mutateFieldStride*(layout: BlockLayout, fieldName: string, newStride: int32): BlockLayout =
  result = layout
  for i in 0 ..< result.fields.len:
    if result.fields[i].name == fieldName:
      result.fields[i].arrayStride = newStride

func mutateBlockSize*(layout: BlockLayout, newSize: int32): BlockLayout =
  result = layout
  result.totalSize = newSize

func mutateFieldScalarWidth*(layout: BlockLayout, fieldName: string, newWidth: int32): BlockLayout =
  result = layout
  for i in 0 ..< result.fields.len:
    if result.fields[i].name == fieldName:
      result.fields[i].scalarWidth = newWidth

func mutateFieldArrayCount*(layout: BlockLayout, fieldName: string, newCount: int32): BlockLayout =
  result = layout
  for i in 0 ..< result.fields.len:
    if result.fields[i].name == fieldName:
      result.fields[i].arrayCount = newCount

func mutateFieldName*(layout: BlockLayout, oldName, newName: string): BlockLayout =
  result = layout
  for i in 0 ..< result.fields.len:
    if result.fields[i].name == oldName:
      result.fields[i].name = newName

proc parseIntAfter(line, key: string, defaultVal: int32 = -1'i32): int32 =
  let idx = line.find(key)
  if idx < 0:
    return defaultVal
  var pos = idx + key.len
  while pos < line.len and line[pos] == ' ':
    inc pos
  var endPos = pos
  if endPos < line.len and line[endPos] == '-':
    inc endPos
  while endPos < line.len and line[endPos] in {'0'..'9'}:
    inc endPos
  if endPos == pos:
    return defaultVal
  try:
    result = int32(parseInt(line[pos ..< endPos]))
  except ValueError:
    result = defaultVal

proc parseHexAfter(line, key: string, defaultVal: uint32 = 0'u32): uint32 =
  let idx = line.find(key)
  if idx < 0:
    return defaultVal
  var pos = idx + key.len
  while pos < line.len and line[pos] == ' ':
    inc pos
  var endPos = pos
  while endPos < line.len and line[endPos] in {'0'..'9', 'a'..'f', 'A'..'F'}:
    inc endPos
  if endPos == pos:
    return defaultVal
  try:
    result = uint32(parseHexInt(line[pos ..< endPos]))
  except ValueError:
    result = defaultVal

proc parseGlslangReflection*(output: string, blockName: string = "Scene"): Report[ReflectedBlock] =
  ## Parse the output of `glslangValidator -V -l -q <shader>` into a ReflectedBlock.
  type Section = enum secNone, secUniform, secUniformBlock, secOther
  var sec = secNone
  var blk = ReflectedBlock(name: "", binding: -1'i32, size: -1'i32, fields: @[])
  var foundBlock = false
  let prefix = blockName & "."

  for rawLine in output.splitLines():
    let line = rawLine.strip()
    if line.len == 0:
      continue
    if line == "Uniform reflection:":
      sec = secUniform
      continue
    elif line == "Uniform block reflection:":
      sec = secUniformBlock
      continue
    elif line.endsWith("reflection:"):
      sec = secOther
      continue

    case sec
    of secUniform:
      let colon = line.find(':')
      if colon > 0:
        let fullName = line[0 ..< colon].strip()
        if fullName.startsWith(prefix):
          let rest = line[colon + 1 .. ^1]
          let offset = parseIntAfter(rest, "offset ", -1'i32)
          let glTy = parseHexAfter(rest, "type ", 0'u32)
          let arrCount = parseIntAfter(rest, "size ", 1'i32)
          let arrStride = parseIntAfter(rest, "arrayStride ", 0'i32)
          blk.fields.add(ReflectedField(
            name: fullName,
            offset: offset,
            glType: glTy,
            scalarWidth: scalarWidthForGlType(glTy),
            components: componentsForGlType(glTy),
            arrayCount: arrCount,
            arrayStride: arrStride
          ))
    of secUniformBlock:
      let colon = line.find(':')
      if colon > 0:
        let bName = line[0 ..< colon].strip()
        if bName == blockName:
          let rest = line[colon + 1 .. ^1]
          blk.name = bName
          blk.size = parseIntAfter(rest, "size ", -1'i32)
          blk.binding = parseIntAfter(rest, "binding ", -1'i32)
          foundBlock = true
    else:
      discard

  if not foundBlock:
    return Report[ReflectedBlock](
      issues: @[layoutIssue(
        blockName,
        "Uniform block '" & blockName & "' was not found in glslangValidator reflection output.",
        "Verify the shader declares and references uniform block '" & blockName & "'."
      )]
    )

  Report[ReflectedBlock](value: blk, issues: @[])

proc reflectWithGlslang*(glslSource: string, stageExt: string = "vert",
                         blockName: string = "Scene"): Report[ReflectedBlock] =
  ## Independently compile and reflect a GLSL shader via `glslangValidator -V -l -q`
  ## using temporary files under /tmp. Keeps core layout builds free of GL linkage.
  let validator = findExe("glslangValidator")
  if validator.len == 0:
    return Report[ReflectedBlock](
      issues: @[Issue(
        code: "CAP001",
        message: "glslangValidator not found in PATH for independent SPIR-V layout reflection.",
        hint: "Install glslangValidator or use OpenGL program interface reflection.",
        stage: "layout",
        severity: Severity.error,
        subject: Id(blockName),
        source: Span(path: "", line: 0'i32, column: 0'i32),
        tick: Tick(-1)
      )]
    )

  let pid = getCurrentProcessId()
  let tmpBase = "/tmp/nim_anim_layout_reflect_" & $pid
  let srcPath = tmpBase & "." & stageExt
  let spvPath = tmpBase & ".spv"
  try:
    writeFile(srcPath, glslSource)
    let res = execCmdEx(
      validator & " -V -l -q " & quoteShell(srcPath) & " -o " & quoteShell(spvPath)
    )
    if res.exitCode != 0:
      return Report[ReflectedBlock](
        issues: @[layoutIssue(
          blockName,
          "glslangValidator failed (exit " & $res.exitCode & "): " & res.output.strip(),
          "Fix the GLSL syntax or interface block declaration."
        )]
      )
    return parseGlslangReflection(res.output, blockName)
  except CatchableError as e:
    return Report[ReflectedBlock](
      issues: @[layoutIssue(
        blockName,
        "Failed to invoke glslangValidator for reflection: " & e.msg,
        "Verify /tmp is writable and glslangValidator is executable."
      )]
    )
  finally:
    if fileExists(srcPath): removeFile(srcPath)
    if fileExists(spvPath): removeFile(spvPath)
