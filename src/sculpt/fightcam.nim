## Cameras for fights between giants, and a check on what they show. An operator
## who runs, a lens bolted to a fist, a crash zoom, ground shock at the tripod.
##
## How fast a giant seems to move depends on the lens as much as on the giant: a
## wide view of a swing looks slow and a view from the fist looks fast. `readFight`
## measures each shot as the audience sees it.
import std/[math,algorithm,strformat]
import ./compose
import ./[brawl,ragdoll,wreckage]

type
  View* = tuple[eye,aim:Vec3,mm:float32]
  Reading* = object
    ## One stretch of film, as seen. Sizes and distances in frame heights.
    frames*:int
    fill*:array[2,float32]  ## Mean height of each fighter in frame.
    pace*,rush*:float32     ## Typical and fastest movement of a body across the frame, per frame.
    sweep*:float32          ## Fastest slide of the background, per frame.
    tangle*:float32         ## Share of the smaller fighter lost inside the other's outline.
    off*:float32            ## Share of the pair outside the frame.
    contrast*:float32       ## Fastest tenth over slowest tenth of the movement. 1 never pauses.
  Seen* = object
    ## One frame of a shot: the lens and where every body of the two fighters is.
    view*:View
    bodies*:array[2,seq[array[8,Vec3]]] ## Leave one empty when it is not in the scene.

func hand*(seconds,size:float32):Vec3 =
  ## Breath and footsteps of the operator, metres at the lens. Never smooth.
  vec3(sin(2.3*seconds)+0.5*sin(5.9*seconds+1)+0.22*sin(13.1*seconds),
       0.8*sin(3.1*seconds+2)+0.5*sin(7.7*seconds)+0.25*sin(17.3*seconds+1),
       0.4*sin(1.9*seconds+0.5))*size

func jolt*(hits:openArray[Flash],t:float32,eye:Vec3,least=6e4'f32,most=0.34'f32):Vec3 =
  ## What the ground does to a camera standing on it when a blow lands.
  for h in hits:
    let s=t-h.t
    if s<=0 or s>0.55 or h.energy<least:continue
    let near=1/(1+length(h.at-eye)*0.055'f32)
    let size=min(most,0.0085'f32*pow(h.energy/1e4,0.42))*near
    # The shock builds from rest over a thirtieth of a second. A step inside one
    # exposure photographs as two pictures laid over each other.
    result=result+vec3(sin(71*s)*0.6,sin(97*s+0.5),sin(53*s)*0.3)*(size*exp(-s*9)*smoothstep(0,0.033,s))

func bolted*(body:Pose,at,look:Vec3,mm:float32):View =
  ## A lens fixed to a fist, shoulder or chest. `at` and `look` are points on the
  ## standing machine. The world whips past while the armour holds still.
  (body.point(at),body.point(look),mm)

func crashZoom*(t,start,stop,wide,long:float32):float32 =
  ## Snap from one lens to another, overshoot a little and settle, by hand.
  if t<=start:return wide
  let u=(t-start)/max(1e-3'f32,stop-start)
  let e=if u>=1:1+0.05'f32*exp(-(u-1)*5)*cos((u-1)*9) else:u*u*(3-2*u)*(1+0.05'f32*u*u*u)
  wide*pow(long/wide,e)

func around*(middle:Vec3,distance,height,degrees:float32):Vec3 =
  ## A point on a circular track. 0 degrees is +Z of the middle.
  middle+vec3(distance*sin(degToRad(degrees)),height-middle[1],distance*cos(degToRad(degrees)))

proc corners(size:Vec3,at:Pose):array[8,Vec3] =
  let h=size*0.5'f32
  for k in 0..7:
    result[k]=at.point(vec3((if (k and 1)>0:h[0] else: -h[0]),(if (k and 2)>0:h[1] else: -h[1]),(if (k and 4)>0:h[2] else: -h[2])))

proc hullsAt*(r:RagdollTake,b:Build,t:float32):seq[array[8,Vec3]] =
  ## Corners of every body in the world.
  for l in Limb:result.add corners(b.hulls[l].size,r.bodyAt(b.id(l),t))

proc hullsOf*(b:Build,c:Carry):seq[array[8,Vec3]] =
  ## The same for a pose no solver has touched, such as an authored run.
  for l in Limb:result.add corners(b.hulls[l].size,c.carryOf(l)*moveBy(b.hulls[l].centre[0],b.hulls[l].centre[1],b.hulls[l].centre[2])*b.hulls[l].turn)

type Flat=tuple[x,y:float32,ok:bool]
func onto(v:View,p:Vec3,gate:float32):Flat =
  ## Frame heights from the middle of the picture.
  let z=unit(v.aim-v.eye)
  let x=unit(cross(z,vec3(0,1,0)))
  let y=cross(x,z)
  let d=p-v.eye
  let depth=dot(d,z)
  if depth<0.15:return (0'f32,0'f32,false)
  (dot(d,x)/depth*v.mm/gate,dot(d,y)/depth*v.mm/gate,true)

const rows=54
proc readFight*(shot:openArray[Seen],aspect:float32,gate=24'f32):Reading =
  ## Measure one shot, a frame per entry. Gate is the height of the film in
  ## millimetres, as given to `lens`.
  if shot.len==0:raise newException(ValueError,"Nothing to read")
  let wide=int(rows.float32*aspect)
  result.frames=shot.len
  var speeds:seq[float32]
  var lost,area,out0=0'f32
  var was:array[2,seq[Flat]]
  for n,f in shot:
    var mask=newSeq[uint8](rows*wide)
    var now:array[2,seq[Flat]]
    for who in 0..1:
      var (lo,hi)=(9'f32,-9'f32)
      for body in f.bodies[who]:
        var q:seq[Flat]
        var middle=vec3(0,0,0)
        for c in body:
          middle=middle+c*0.125'f32
          let p=f.view.onto(c,gate)
          if p.ok:q.add p
        now[who].add f.view.onto(middle,gate)
        if q.len<3:continue
        # Fill the outline of the eight corners, a row at a time.
        var (top,bottom)=(-9'f32,9'f32)
        for p in q:
          top=max(top,p.y)
          bottom=min(bottom,p.y)
        lo=min(lo,max(bottom,-0.5'f32))
        hi=max(hi,min(top,0.5'f32))
        for r in 0..<rows:
          let y=0.5'f32-(r.float32+0.5)/rows
          if y<bottom or y>top:continue
          var (a,b)=(9'f32,-9'f32)
          for i in 0..<q.len:
            for j in i+1..<q.len:
              if (q[i].y-y)*(q[j].y-y)>0 or q[i].y==q[j].y:continue
              let x=q[i].x+(q[j].x-q[i].x)*(y-q[i].y)/(q[j].y-q[i].y)
              a=min(a,x)
              b=max(b,x)
          for c in max(0,int((a+aspect/2)*rows))..min(wide-1,int((b+aspect/2)*rows)):
            mask[r*wide+c]=mask[r*wide+c] or uint8(1 shl who)
      if hi>lo:result.fill[who]+=(hi-lo)/shot.len.float32
      if n>0 and was[who].len==now[who].len:
        for i,p in now[who]:
          let q=was[who][i]
          if p.ok and q.ok:speeds.add hypot(p.x-q.x,p.y-q.y)
    for who in 0..1:
      for p in now[who]:
        if not p.ok or abs(p.x)>aspect/2 or abs(p.y)>0.5:out0+=1/((now[0].len+now[1].len)*shot.len).float32
    was=now
    var own:array[4,int]
    for m in mask:inc own[m]
    let small=min(own[1],own[2])
    if own[3]+small>0:
      lost+=own[3].float32
      area+=(own[3]+small).float32
    if n>0:
      # Background far behind the pair, for whip pans.
      let far=f.view.eye+unit(f.view.aim-f.view.eye)*400'f32
      let q=shot[n-1].view.onto(far,gate)
      result.sweep=max(result.sweep,if q.ok:hypot(q.x,q.y) else:9)
  result.off=out0
  result.tangle=if area>0:lost/area else:0
  if speeds.len>0:
    speeds.sort
    result.pace=speeds[speeds.len div 2]
    result.rush=speeds[int(speeds.high.float32*0.98)]
    let tenth=max(1,speeds.len div 10)
    var quiet,loud=0'f32
    for i in 0..<tenth:
      quiet+=speeds[i]
      loud+=speeds[^(i+1)]
    result.contrast=loud/max(1e-6'f32,quiet)

func notes*(r:Reading,shutter=0.48'f32):seq[string] =
  ## What a viewer would trip over. The limits are this engine's own, set by
  ## looking at shots that did and did not read.
  if r.fill[0]+r.fill[1]>0 and max(r.fill[0],r.fill[1])<0.3:result.add "both fighters are small: go longer or closer"
  if r.tangle>0.6:result.add &"{r.tangle*100:.0f}% of the smaller fighter is lost in the other: move round to the side"
  if r.fill[0]+r.fill[1]<=0:result.add "no fighter in this shot"
  elif r.off>0.45:result.add &"{r.off*100:.0f}% of the pair is out of frame"
  if r.pace*shutter>0.06:result.add "everything smears: slow the ramp, widen the lens or ride with a body"
  if r.rush>0 and r.pace<0.0015 and r.rush<0.02:result.add "reads as slow motion: closer lens, or cut to the hit"
  if r.frames<10 and r.tangle>0.45:result.add "too short to read a tangled pose"
  if r.contrast<4 and r.frames>24:result.add "no pauses: hold the poses, hurry between them"

type Pop* = tuple[t:float32,body:int,metres:float32]
proc pops*(bodies:proc(t:float32):seq[array[8,Vec3]],first,past:float32,limit=0.25'f32,hz=240):seq[Pop] =
  ## Instants where a body teleports: a planted boot running out of leg, or authored
  ## motion handed to a simulation in another pose. On film it is one smeared or doubled
  ## frame that single stills miss. A step counts when it is `limit` metres longer
  ## than the ones on both sides, so honest speed passes however high.
  let dt=1'f32/hz.float32
  let count=int(ceil((past-first)*hz.float32))
  var was=bodies(first)
  var steps:seq[seq[float32]]
  for i in 1..count:
    let now=bodies(min(past,first+i.float32*dt))
    var row=newSeq[float32](min(now.len,was.len))
    for b in 0..<row.len:
      for k in 0..7:row[b]=max(row[b],length(now[b][k]-was[b][k]))
    steps.add row
    was=now
  for i in 0..<steps.len:
    var worst:Pop
    for b,d in steps[i]:
      let before=if i>0 and b<steps[i-1].len:steps[i-1][b] else:0'f32
      let after=if i<steps.high and b<steps[i+1].len:steps[i+1][b] else:0'f32
      # At an end of the span there is only one side to compare with.
      let usual=max(before,after)
      if d-usual>max(limit,worst.metres):worst=(first+(i+1).float32*dt,b,d-usual)
    if worst.metres>0:result.add worst

type Block* = tuple[corners:array[8,Vec3],dye:Vec3]
proc sketch*(view:View,blocks:openArray[Block],wide,high:int,gate=24'f32):string =
  ## One frame of an animatic as a PPM: solid blocks on a road with a five metre
  ## grid, through the film's own lens. A whole fight draws in seconds, so settle the
  ## choreography, screen direction and cuts here before anything is rendered.
  ## Corners count x, then y, then z, as `hullsAt` gives them.
  const sun=vec3(0.45,0.8,0.39)
  let z=unit(view.aim-view.eye)
  let x=unit(cross(z,vec3(0,1,0)))
  let y=cross(x,z)
  let k=view.mm/gate*high.float32
  var depth=newSeq[float32](wide*high)
  result="P6\n" & $wide & " " & $high & "\n255\n"
  let head=result.len
  result.setLen(head+wide*high*3)
  proc ink(buffer:var string,i:int,c:Vec3) =
    for n in 0..2:buffer[head+i*3+n]=char(int(clamp(c[n],0'f32,1'f32)*255))
  for j in 0..<high:
    for i in 0..<wide:
      let d=z+x*((i.float32+0.5-wide.float32/2)/k)+y*((high.float32/2-j.float32-0.5)/k)
      let n=j*wide+i
      depth[n]=1e9
      if d[1]<0 and view.eye[1]>0:
        let s= -view.eye[1]/d[1]
        let p=view.eye+d*s
        depth[n]=s+0.02
        let far=exp(-s*0.012'f32)
        let edge=0.03'f32+0.0016'f32*s
        let line=abs(p[0]-round(p[0]/5)*5)<edge or abs(p[2]-round(p[2]/5)*5)<edge
        let curb=abs(p[0])>11.2
        result.ink(n,vec3(0.60,0.57,0.55)*(1-far)+(if line:vec3(0.62,0.6,0.55) elif curb:vec3(0.42,0.4,0.38) else:vec3(0.27,0.27,0.29))*far)
      else:result.ink(n,vec3(0.62,0.66,0.74)-vec3(0.25,0.2,0.1)*clamp(d[1],0'f32,1'f32))
  const sides=[[0,2,6,4],[1,5,7,3],[0,4,5,1],[2,3,7,6],[0,1,3,2],[4,6,7,5]]
  for b in blocks:
    var middle=vec3(0,0,0)
    for c in b.corners:middle=middle+c*0.125'f32
    for f in sides:
      let (p0,p1,p2)=(b.corners[f[0]],b.corners[f[1]],b.corners[f[2]])
      var normal=cross(p1-p0,p2-p0)
      if length(normal)<1e-9:continue
      normal=unit(normal)
      if dot(normal,p0-middle)<0:normal=normal*(-1'f32)
      if dot(normal,view.eye-p0)<=0:continue
      let tint=b.dye*(0.42'f32+0.62'f32*max(0'f32,dot(normal,sun)))
      # Clip against a plane just past the glass, then fill as a fan.
      var poly:seq[Vec3]
      for i in 0..3:
        let (a,c)=(b.corners[f[i]]-view.eye,b.corners[f[(i+1) mod 4]]-view.eye)
        let (u,v)=(dot(a,z)-0.1'f32,dot(c,z)-0.1'f32)
        if u>=0:poly.add a
        if (u<0)!=(v<0):poly.add a+(c-a)*(u/(u-v))
      if poly.len<3:continue
      var q:seq[tuple[x,y,w:float32]]
      for v in poly:
        let d=dot(v,z)
        q.add (wide.float32/2+dot(v,x)/d*k,high.float32/2-dot(v,y)/d*k,1/d)
      for t in 1..<q.high:
        let (a,g,h)=(q[0],q[t],q[t+1])
        let area=(g.x-a.x)*(h.y-a.y)-(h.x-a.x)*(g.y-a.y)
        if abs(area)<1e-4:continue
        for j in max(0,int(min(a.y,min(g.y,h.y))))..min(high-1,int(max(a.y,max(g.y,h.y)))):
          for i in max(0,int(min(a.x,min(g.x,h.x))))..min(wide-1,int(max(a.x,max(g.x,h.x)))):
            let (px,py)=(i.float32+0.5,j.float32+0.5)
            let u=((px-a.x)*(h.y-a.y)-(h.x-a.x)*(py-a.y))/area
            let v=((g.x-a.x)*(py-a.y)-(px-a.x)*(g.y-a.y))/area
            if u<0 or v<0 or u+v>1:continue
            let d=1/(a.w+(g.w-a.w)*u+(h.w-a.w)*v)
            if d<depth[j*wide+i]:
              depth[j*wide+i]=d
              result.ink(j*wide+i,tint)
