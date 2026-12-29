import std/os
import sculpt/[wardroberack,recovery,contacts]
import ../../examples/outskirts/[collection,passage,principals,arm_pass,steady,regain]

static:
  doAssert not compiles(block:
    const bad=patterns[tweed].withSuitFinish(collarRoll=3)
    discard bad)
  doAssert not compiles(block:
    const bad=patterns[tweed].withSuitFinish(collarRoll=15)
    discard bad)
  doAssert not compiles(block:
    const bad=patterns[tweed].withSuitFinish(cuffShow=15)
    discard bad)
  doAssert not compiles(block:
    const bad=garment(shawl,patterns[shawl].withSuitFinish())
    discard bad)
  doAssert graphiteSuit.outerGarment.pattern.waistEase <
    graphiteSuit.outerGarment.pattern.chestEase
  for look in Look:
    for who in Player:
      doAssert collection[look].onActor(who).wearer==who
      doAssert collection[look].onActor(who).garment==collection[look].onActor(edrinVale).garment
  doAssert not compiles(block:
    discard outfit:
      wear garment(pullover)
      fit everydayKnit
      fabric charcoalWool
      trousers vec3(0,0,0))
  doAssert not compiles(block:
    discard outfit:
      wear garment(pullover)
      fit everydayKnit
      fabric charcoalWool
      trousers vec3(0,0,0)
      shoes vec3(0,0,0)
      shoes vec3(1,1,1))
  doAssert not compiles(block:
    discard outfit:
      wear garment(pullover)
      fit everydayKnit
      detail GarmentDetail.field
      fabric charcoalWool
      trousers vec3(0,0,0)
      shoes vec3(0,0,0))

for bad in [NaN.float32,-0.01'f32,1.01'f32]:
  var caught=false
  try:discard makeOutfit(garment(pullover),everydayKnit,charcoalWool,vec3(0,bad,0),vec3(0,0,0))
  except ValueError:caught=true
  doAssert caught

func part(art:Sculpture,name:string):Piece =
  for p in art.pieces:
    if p.id.string==name:return p
  raise newException(ValueError,"Missing part " & name)

let allFrames=getEnv("WARDROBE_TRACE")=="1"
echo "look,actor,frame,hand_to_top_mm,hand_to_hip_pocket_mm,top_to_trousers_mm,peak_turn_deg"
for who in Player:
  if getEnv("WARDROBE_ACTOR")!="" and $who!=getEnv("WARDROBE_ACTOR"):continue
  let free=steadyBody(who,armPass(who,walkingIntent(manners[who])),frameCount=durationFrames)
  for look in Look:
    if look.ord mod 3!=who.ord:continue
    let clothes=collection[look]
    let rig=free.dressed(clothes)
    doAssert rig.free==free.free and free.wardrobe==nil and free.pants==nil
    let prefix="/" & $who & "/"
    let top=prefix & (if look==field:"tunic" else:"coat")
    let trim=prefix & "tailoring/"
    for n in 52..79:
      if not allFrames and n notin [52,63,79]:continue
      var art:Sculpture
      art.addWalker(who,Tick(n*2000),rig)
      doAssert art.part(prefix & "seat").finish.base==clothes.trouserFinish.base
      doAssert art.part(prefix & "foot0/upper").finish.base==clothes.shoeFinish.base
      doAssert rig.sampleDrape(Tick(n*2000)).wornFabric==clothes.onActor(who).garment.cloth
      var hand,pocket=Inf.float32
      var gap=art.surfaceGap(top,prefix & "seat").toFloat32
      var peak:float32
      if look==graphite:
        # Cross-section at the nape in the moving garment's own frame.
        let leaf=art.part(trim & "roll").mesh
        let shirt=art.part(trim & "turnover").mesh
        for panel in [leaf,shirt]:
          for v in panel.vertices:doAssert isFinite(v.rawVec3)
        let root=leaf.vertices[56].rawVec3
        let edge=leaf.vertices[28*113+56].rawVec3
        let chord=unit(edge-root)
        let mid=leaf.vertices[14*113+56].rawVec3-root
        let rise=length(mid-chord*dot(mid,chord))
        let depth=length(leaf.vertices[32*113+56].rawVec3-edge)
        let linen=shirt.vertices[64].rawVec3[1]-root[1]
        echo "Nape curvature, return and shirt reveal in mm ",rise*1000," ",depth*1000," ",linen*1000
        doAssert rise>0.003 and depth in 0.005'f32..0.008'f32 and linen>0.002
      for i in 0..1:
        let side= $(2*i-1)
        let palm=prefix & "hand" & $i & "/flesh"
        hand=min(hand,art.surfaceGap(palm,top).toFloat32)
        gap=min(gap,art.surfaceGap(top,prefix & "trouser" & $i).toFloat32)
        if look in {chore,field,varsity,graphite}:
          let bag=if look==varsity:"welts" & side & "/pocket"
                  elif look==graphite:"quarter" & side & "/flap"
                  else:"hipPocket" & side & "/patch"
          pocket=min(pocket,art.surfaceGap(palm,trim & bag).toFloat32)
        if look==graphite:
          for v in art.part(trim & "lapel" & side & "/gorge").mesh.vertices:
            doAssert isFinite(v.rawVec3)
          let cuff=art.part(trim & "quarter" & side & "/shirtCuff").mesh
          for vertex in cuff.vertices:doAssert isFinite(vertex.rawVec3)
          # Check the cuff length along the material, even with the
          # forearm swung up. The first 8 mm lie inside the sleeve.
          for col in 0..<64:
            let span=length((cuff.vertices[5*64+col]-cuff.vertices[col]).rawVec3)
            doAssert span in 0.013'f32..0.025'f32
        for angle in art.part(trim & "sleeve" & side).mesh.capTurns:
          peak=max(peak,angle)
      echo look,",",who,",",n,",",hand*1000,",",(if pocket==Inf:"" else: $(pocket*1000)),",",gap*1000,",",peak
      doAssert hand>0 and pocket>0 and gap>0 and peak<40
