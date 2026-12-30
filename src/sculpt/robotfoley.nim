## Robot foley. Film robots are scored joint by joint: every limb that moves has a start,
## a travel and a stop, and every panel of a transformation has its own latch. This reads
## those moments off the motion, so sound lands on what the picture really does.
##
##   strokes   split one joint's speed into separate movements
##   panels    find every part of a machine that moves against what carries it
##   latches   the few stops the ear can part, hardest first
##   chatter   how busy all the small parts are, for a texture under the latches
##
## It decides when and how hard. A sound rig decides what it sounds like.
import std/[math,tables,strutils,algorithm]
import ./compose

type
  Stroke* = object
    start*,stop*:float32
    travel*:float32   ## Radians or metres, whatever the speed was in.
    fastest*:float32
    hard*:float32     ## Speed lost in the last moment. A slam is high, an easing is low.
  Panel* = object
    name*:string
    size*:float32     ## Metres across.
    at*:Vec3          ## Where it is in the world as it stops.
    stroke*:Stroke

func strokes*(speed:openArray[float32],rate:float32,first=0'f32,floor=0.35'f32,least=0.08'f32):seq[Stroke] =
  ## `speed` sampled `rate` times a second from `first`. A movement starts above `floor`,
  ## and ends when it has lost most of its speed, so a joint that slows and goes again is
  ## two movements. One that travels less than `least` is not worth a sound.
  if rate<=0:raise newException(ValueError,"strokes needs samples a second")
  let look=max(1,int(rate*0.045))
  var going=false
  var s:Stroke
  var low=0'f32
  template finish(i:int) =
    s.stop=first+i.float32/rate
    for k in max(0,i-look)..min(speed.high,i+look):
      s.hard=max(s.hard,speed[max(0,k-look)]-speed[k])
    if s.travel>=least:result.add s
    going=false
    low=speed[min(i,speed.high)]
  for i,v in speed:
    if going:
      s.travel+=v/rate
      s.fastest=max(s.fastest,v)
      if v<max(floor,0.38'f32*s.fastest):finish(i)
    else:
      low=min(low,v)
      if v>floor and v>low*1.6'f32+0.1'f32*floor:
        going=true
        s=Stroke(start:first+i.float32/rate,fastest:v)
  if going:finish(speed.len)

type Watched=object
  size,scale:float32
  middle,edge:Vec3
  carrier:string
  last:array[2,Vec3]
  seen:int
  speed:seq[float32]
  where:seq[Vec3]

type Seat=object
  ## Where a mount is and which way it faces, whatever its pieces are stretched by.
  x,y,z,at:Vec3
  scale:float32
func seat(p:Affine):Seat =
  let c=p.cols
  let (a,b)=(vec3(c[0][0],c[0][1],c[0][2]),vec3(c[1][0],c[1][1],c[1][2]))
  result.scale=length(a)
  result.x=unit(a)
  result.y=unit(b-result.x*dot(b,result.x))
  result.z=cross(result.x,result.y)
  result.at=vec3(c[3][0],c[3][1],c[3][2])
func within(s:Seat,p:Vec3):Vec3 =
  let d=p-s.at
  vec3(dot(d,s.x),dot(d,s.y),dot(d,s.z))
func parent(s:string):string =
  let k=s.rfind('/')
  if k<=0:"" else:s[0..<k]

proc panels*(build:proc(a:var Sculpture,t:float32),frame:proc(t:float32):Pose,start,stop:float32,
    rate=60'f32,depth=3,floor=0.10'f32,least=0.025'f32):seq[Panel] =
  ## Build the machine again and again through a change and follow every mechanism in it.
  ## A mechanism is all the pieces under one mount, and it moves against the nearest mount
  ## above it that has pieces of its own. The first `depth` names of a path are the limb,
  ## which moves against `frame`, the machine's own body.
  if stop<=start:raise newException(ValueError,"panels needs a stretch of time")
  var all:OrderedTable[string,Watched]
  let count=int((stop-start)*rate)+1
  for i in 0..<count:
    let t=start+i.float32/rate
    var a:Sculpture
    a.build(t)
    let body=t.frame.seat
    var here:Table[string,tuple[seat:Seat,middle,edge:Vec3]]
    var limb:Table[string,string]
    for p in a.pieces:
      let name=string(p.id).parent
      if name.len==0 or name in here:continue
      let seat=p.toWorld.seat
      let part=name.split('/',depth+1)[0..min(depth,name.count('/'))].join("/")
      if part notin limb:limb[part]=name
      if name notin all:
        var lo=vec3(1e9,1e9,1e9)
        var hi=lo*(-1'f32)
        for v in p.mesh.vertices:
          let q=v.rawVec3
          for k in 0..2:
            lo[k]=min(lo[k],q[k])
            hi[k]=max(hi[k],q[k])
        var w=Watched(scale:seat.scale,middle:(lo+hi)*0.5'f32,edge:hi,seen: -9)
        w.size=length(p.toWorld.apply(localPoint(hi[0],hi[1],hi[2])).rawVec3-p.toWorld.apply(localPoint(lo[0],lo[1],lo[2])).rawVec3)
        w.carrier=part
        w.speed.setLen count
        w.where.setLen count
        all[name]=w
      let w {.cursor.}=all[name]
      here[name]=(seat,p.toWorld.apply(localPoint(w.middle[0],w.middle[1],w.middle[2])).rawVec3,
        p.toWorld.apply(localPoint(w.edge[0],w.edge[1],w.edge[2])).rawVec3)
    for name,at in here:
      var up=name.parent
      while up.len>0 and up notin here:up=up.parent
      let part=all[name].carrier
      if up.len==0 and limb[part]!=name:up=limb[part]
      let base=if up.len>0 and up!=name:here[up].seat else:body
      # A machine that grows as it opens is not moving its parts.
      let grown=at.seat.scale/all[name].scale
      let now=[base.within(at.middle)*(1/grown),base.within(at.edge)*(1/grown)]
      if all[name].seen==i-1:
        all[name].speed[i]=rate*max(length(now[0]-all[name].last[0]),length(now[1]-all[name].last[1]))
      all[name].last=now
      all[name].seen=i
      all[name].where[i]=at.middle
  for name,w in all:
    # A part that is swapped for another jumps. It did not travel there.
    var v=w.speed
    for x in v.mitems:
      if x>30:x=0
    for s in v.strokes(rate,start,floor,least):
      result.add Panel(name:name,size:w.size,stroke:s,at:w.where[clamp(int((s.stop-start)*rate)-1,0,count-1)])
  result=result.sortedByIt(it.stroke.stop)

func weight*(p:Panel):float32 =
  ## How loud its latch is. Size counts most: plate weighs with its area.
  p.size*p.size*sqrt(max(0'f32,p.stroke.hard))

func latches*(all:openArray[Panel],gap=0.055'f32,most=40):seq[Panel] =
  ## The hardest stops, never two closer than the ear can part.
  for p in all.sortedByIt(-it.weight):
    if result.len>=most:break
    block fits:
      for q in result:
        if abs(q.stroke.stop-p.stroke.stop)<gap:break fits
      result.add p
  result=result.sortedByIt(it.stroke.stop)

func chatter*(all:openArray[Panel],t:float32,below=0.45'f32):float32 =
  ## How many parts smaller than `below` metres are moving, each counted by how fast it goes.
  for p in all:
    if p.size<below and t>=p.stroke.start and t<p.stroke.stop:
      result+=min(1'f32,p.stroke.travel/max(0.02'f32,p.stroke.stop-p.stroke.start))
func heaving*(all:openArray[Panel],t:float32,over=0.45'f32):float32 =
  ## The same for the big plates, counted by area too.
  for p in all:
    if p.size>=over and t>=p.stroke.start and t<p.stroke.stop:
      result+=p.size*p.size*min(3'f32,p.stroke.travel/max(0.02'f32,p.stroke.stop-p.stroke.start))
