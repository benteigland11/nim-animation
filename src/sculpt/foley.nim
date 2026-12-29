## Independent of rendering and shutter sampling. One tick per 48 kHz sample.
import std/[json, tables]
import ./forms
export forms

type
  SoundStage* = object
    duration: int64
    hits, curves: JsonNode
  Listener* = object
    eye: Point[World]
    right: Vec3
  FoleyImpact* = object
    id*: string
    tick*: Tick
    impulse*, pan*, distance*: float32
  FoleyControlSample* = object
    tick*: Tick
    level*, pan*, distance*: float32

func soundStage*(duration: Tick): SoundStage =
  if int64(duration) <= 0: raise newException(ValueError,"Expected positive audio duration")
  SoundStage(duration:int64(duration), hits:newJArray(), curves:newJObject())

func listener*(eye, target: Point[World], up = worldDirection(0,1,0)): Listener =
  ## Align pan with screen right on the same moving mount as the shot.
  if not isFinite(eye) or not isFinite(target) or not isFinite(up):
    raise newException(ValueError,"Invalid sound pose")
  Listener(eye:eye, right:unit(cross((target-eye).rawVec3,up.rawVec3)))

func locate*(mic:Listener, source:Point[World]):tuple[pan,distance:float32] =
  let offset = (source-mic.eye).rawVec3
  let d = length(offset)
  if not isFinite(d) or length(mic.right)<0.99:
    raise newException(ValueError,"Invalid source or listener")
  ((if d==0: 0'f32 else: clamp(dot(mic.right,offset)/d,-1'f32,1'f32)), d)

func check(stage:SoundStage,id:string,t:Tick,level:float32) =
  if id.len==0 or int64(t)<0 or int64(t)>=stage.duration or level<0 or not isFinite(level):
    raise newException(ValueError,"Invalid sound name, tick or intensity")

proc impact*(stage:var SoundStage,id:string,t:Tick,impulse:float32,mic:Listener,source:Point[World]) =
  ## Instant contact. Impulse in N s. Overlapping strikes are preserved.
  stage.check(id,t,impulse)
  let (pan,distance) = mic.locate(source)
  stage.hits.add %*{"id":id,"tick":int64(t),"impulse":impulse,"pan":pan,"distance":distance}

proc control*(stage:var SoundStage,id:string,t:Tick,level:float32,mic:Listener,source:Point[World]) =
  ## Absolute sample, user-defined nonnegative drive, screen pan, range in metres.
  stage.check(id,t,level)
  let (pan,distance) = mic.locate(source)
  if not stage.curves.hasKey(id): stage.curves[id] = newJArray()
  let curve = stage.curves[id]
  if curve.len>0 and curve[curve.len-1][0].getBiggestInt >= int64(t):
    raise newException(ValueError,"Controls must increase on track " & id)
  curve.add %*[int64(t),level,pan,distance]

func cueSheet*(stage:SoundStage):JsonNode =
  if stage.duration<=0: raise newException(ValueError,"Uninitialized sound stage")
  %*{"rate":48000,"samples":stage.duration,"impacts":stage.hits.copy(),"controls":stage.curves.copy()}

func parseImpactsArray(arr: JsonNode): seq[FoleyImpact] =
  if arr == nil or arr.kind != JArray: return @[]
  result = newSeqOfCap[FoleyImpact](arr.len)
  for node in arr:
    result.add FoleyImpact(
      id: node["id"].getStr,
      tick: Tick(node["tick"].getBiggestInt),
      impulse: float32(node["impulse"].getFloat),
      pan: float32(node["pan"].getFloat),
      distance: float32(node["distance"].getFloat),
    )

func parseControlTrack(arr: JsonNode): seq[FoleyControlSample] =
  if arr == nil or arr.kind != JArray: return @[]
  result = newSeqOfCap[FoleyControlSample](arr.len)
  for row in arr:
    result.add FoleyControlSample(
      tick: Tick(row[0].getBiggestInt),
      level: float32(row[1].getFloat),
      pan: float32(row[2].getFloat),
      distance: float32(row[3].getFloat),
    )

func cueImpacts*(stage: SoundStage): seq[FoleyImpact] =
  ## Typed snapshot of all recorded impacts on `stage` (avoids raw JArray/JObject JSON indexing).
  parseImpactsArray(stage.hits)

func cueImpacts*(sheet: JsonNode): seq[FoleyImpact] =
  ## Parse the `"impacts"` array from a `cueSheet()` JSON object into typed `FoleyImpact`s.
  if sheet == nil or sheet.kind != JObject or not sheet.hasKey("impacts"): return @[]
  parseImpactsArray(sheet["impacts"])

func cueControlTracks*(stage: SoundStage): seq[string] =
  ## Names of all recorded continuous control tracks on `stage`.
  if stage.curves == nil or stage.curves.kind != JObject: return @[]
  for k, _ in stage.curves.pairs:
    result.add k

func cueControlTracks*(sheet: JsonNode): seq[string] =
  ## Names of all continuous control tracks in a `cueSheet()` JSON object.
  if sheet == nil or sheet.kind != JObject or not sheet.hasKey("controls"): return @[]
  let obj = sheet["controls"]
  if obj.kind != JObject: return @[]
  for k, _ in obj.pairs:
    result.add k

func cueControls*(stage: SoundStage, id: string): seq[FoleyControlSample] =
  ## Typed control samples for track `id` on `stage` (empty if track does not exist).
  if stage.curves == nil or stage.curves.kind != JObject or not stage.curves.hasKey(id):
    return @[]
  parseControlTrack(stage.curves[id])

func cueControls*(sheet: JsonNode, id: string): seq[FoleyControlSample] =
  ## Typed control samples for track `id` from a `cueSheet()` JSON object.
  if sheet == nil or sheet.kind != JObject or not sheet.hasKey("controls"): return @[]
  let obj = sheet["controls"]
  if obj.kind != JObject or not obj.hasKey(id): return @[]
  parseControlTrack(obj[id])

func cueControls*(stage: SoundStage): Table[string, seq[FoleyControlSample]] =
  ## All recorded control tracks on `stage` mapped by track ID.
  for id in stage.cueControlTracks:
    result[id] = stage.cueControls(id)

func cueControls*(sheet: JsonNode): Table[string, seq[FoleyControlSample]] =
  ## All continuous control tracks from a `cueSheet()` JSON object mapped by track ID.
  for id in sheet.cueControlTracks:
    result[id] = sheet.cueControls(id)
