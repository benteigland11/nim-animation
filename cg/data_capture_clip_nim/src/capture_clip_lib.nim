## Recorded human motion from Biovision Hierarchy (BVH) text. Parse a clip once,
## then ask where any joint is, how it is turned and how fast it moves, at any time.
import std/[math,strutils]

type
  Vec* = array[3,float64]
  Turn* = array[3,Vec]          ## Rows of a rotation matrix. Column vectors.
  Channel* = enum xPos,yPos,zPos,xTurn,yTurn,zTurn
  Joint* = object
    name*:string
    parent*:int                 ## -1 is the root.
    offset*:Vec                 ## From the parent, at rest.
    tip*:Vec                    ## End site from this joint. Zero when it has children.
    channels*:seq[Channel]
    first*:int                  ## Column of its first channel.
  Clip* = object
    joints*:seq[Joint]
    values*:seq[float32]        ## Rows of `columns` channel values.
    columns*,frames*:int
    interval*:float64           ## Seconds per frame.
    unit*:float64               ## Metres per file unit.
  Stance* = object
    ## Every joint at one instant, metres, world axes of the file.
    at*:seq[Vec]
    turn*:seq[Turn]
    tip*:seq[Vec]
  Burst* = object
    ## One fast stroke of a joint: when it starts, peaks and is spent.
    start*,peak*,stop*:float64
    speed*:float64              ## Metres per second at the peak.

const upright*:Turn=[[1.0,0,0],[0.0,1,0],[0.0,0,1]]

func `+`(a,b:Vec):Vec=[a[0]+b[0],a[1]+b[1],a[2]+b[2]]
func `-`(a,b:Vec):Vec=[a[0]-b[0],a[1]-b[1],a[2]-b[2]]
func size(a:Vec):float64=sqrt(a[0]*a[0]+a[1]*a[1]+a[2]*a[2])
func apply*(m:Turn,v:Vec):Vec =
  for i in 0..2:result[i]=m[i][0]*v[0]+m[i][1]*v[1]+m[i][2]*v[2]
func `*`*(a,b:Turn):Turn =
  for i in 0..2:
    for j in 0..2:result[i][j]=a[i][0]*b[0][j]+a[i][1]*b[1][j]+a[i][2]*b[2][j]
func about(axis:int,degrees:float64):Turn =
  let a=degToRad(degrees)
  let (j,k)=((axis+1) mod 3,(axis+2) mod 3)
  result=upright
  result[j][j]=cos(a)
  result[k][k]=cos(a)
  result[j][k]= -sin(a)
  result[k][j]=sin(a)

func fail(line:int,why:string) =
  raise newException(ValueError,"Motion clip line " & $line & ": " & why)

func readClip*(text:string,unit=1.0):Clip =
  ## Parse BVH text. `unit` is metres per file unit. The CMU library, for one, is
  ## in inches over 0.45, which is 0.0254/0.45.
  if not (unit>0 and unit<Inf):raise newException(ValueError,"Motion clip unit must be positive")
  result.unit=unit
  let lines=text.splitLines
  var n=0
  var open:seq[int]    # Joint per brace. -2 is an end site.
  var latest= -1
  var ending=false
  while true:
    if n>=lines.len:fail(n,"no MOTION section")
    let w=lines[n].splitWhitespace
    inc n
    if w.len==0:continue
    template number(i:int):float64 =
      if i>=w.len:fail(n,"missing number")
      try:parseFloat(w[i])
      except ValueError:
        fail(n,"not a number, " & w[i])
        0.0
    case w[0].toUpperAscii
    of "HIERARCHY":discard
    of "ROOT","JOINT":
      if w.len<2:fail(n,"unnamed joint")
      result.joints.add Joint(name:w[1],parent:(if open.len>0:open[^1] else: -1),first:result.columns)
      latest=result.joints.high
    of "END":ending=true
    of "{":
      open.add(if ending: -2 else:latest)
      ending=false
    of "}":
      if open.len==0:fail(n,"closes nothing")
      open.setLen(open.len-1)
    of "OFFSET":
      if open.len==0:fail(n,"offset outside a joint")
      let v=[number(1)*unit,number(2)*unit,number(3)*unit]
      if open[^1] == -2:result.joints[open[^2]].tip=v
      else:result.joints[open[^1]].offset=v
    of "CHANNELS":
      if open.len==0 or open[^1]<0:fail(n,"channels outside a joint")
      let count=int(number(1))
      if count<0 or w.len<2+count:fail(n,"channel list is short")
      for i in 0..<count:
        result.joints[open[^1]].channels.add(case w[2+i].toLowerAscii
          of "xposition":xPos
          of "yposition":yPos
          of "zposition":zPos
          of "xrotation":xTurn
          of "yrotation":yTurn
          of "zrotation":zTurn
          else:
            fail(n,"unknown channel " & w[2+i])
            xPos)
      result.columns+=count
    of "MOTION":break
    else:fail(n,"unexpected " & w[0])
  if open.len>0 or result.joints.len==0:fail(n,"unfinished skeleton")
  while n<lines.len and result.interval<=0:
    let w=lines[n].splitWhitespace
    inc n
    if w.len==0:continue
    try:
      if w[0].toLowerAscii=="frames:":result.frames=parseInt(w[1])
      elif w.len>=3 and w[0].toLowerAscii=="frame":result.interval=parseFloat(w[2])
      else:fail(n,"expected Frames or Frame Time")
    except ValueError,IndexDefect:fail(n,"bad frame count or time")
  if result.frames<1 or result.interval<=0:fail(n,"no frames")
  result.values=newSeqOfCap[float32](result.frames*result.columns)
  while n<lines.len and result.values.len<result.frames*result.columns:
    var got=0
    for w in lines[n].splitWhitespace:
      try:result.values.add parseFloat(w).float32
      except ValueError:fail(n+1,"not a number, " & w)
      inc got
    inc n
    if got notin [0,result.columns]:fail(n,"has " & $got & " values, the skeleton takes " & $result.columns)
  if result.values.len!=result.frames*result.columns:fail(n,"fewer frames than promised")

func seconds*(c:Clip):float64=(c.frames-1).float64*c.interval
func jointIndex*(c:Clip,name:string):int =
  for i,j in c.joints:
    if cmpIgnoreCase(j.name,name)==0:return i
  raise newException(KeyError,"No joint named " & name)

func stanceAt*(c:Clip,t:float64):Stance =
  ## All joints at time t, clamped to the clip. Angles blend the short way round.
  let s=clamp(t/c.interval,0.0,(c.frames-1).float64)
  let k=min(int(s),max(0,c.frames-2))
  let u=s-k.float64
  for i,j in c.joints:
    var shift=j.offset
    var turn=upright
    for n,ch in j.channels:
      let a=c.values[k*c.columns+j.first+n].float64
      let b=if c.frames>1:c.values[(k+1)*c.columns+j.first+n].float64 else:a
      if ch<=zPos:
        shift[ord(ch)]=(a+(b-a)*u)*c.unit
      else:
        var d=(b-a) mod 360
        if d>180:d-=360
        if d < -180:d+=360
        turn=turn*about(ord(ch)-3,a+d*u)
    if j.parent>=0:
      let p=j.parent
      result.at.add result.at[p]+result.turn[p].apply(shift)
      result.turn.add result.turn[p]*turn
    else:
      result.at.add shift
      result.turn.add turn
    result.tip.add result.at[^1]+result.turn[^1].apply(j.tip)

func speedAt*(c:Clip,joint:int,t:float64,relativeTo= -1,window=0.05):float64 =
  ## Metres per second, averaged over the window. Relative to another joint's
  ## position when given, so a lunge does not count as a punch.
  let a=c.stanceAt(max(0.0,t-window/2))
  let b=c.stanceAt(min(c.seconds,t+window/2))
  var d=b.at[joint]-a.at[joint]
  if relativeTo>=0:d=d-(b.at[relativeTo]-a.at[relativeTo])
  d.size/window

func bursts*(c:Clip,joint:int,least:float64,relativeTo= -1,first=0.0,past=Inf,step=1/60):seq[Burst] =
  ## Every stroke faster than `least`, in order. A stroke runs from the last calm
  ## moment before its peak to the first one after, a quarter of the peak speed.
  let stop=min(past,c.seconds)
  var speeds:seq[float64]
  var t=first
  while t<=stop:
    speeds.add c.speedAt(joint,t,relativeTo)
    t+=step
  for i in 1..<speeds.len-1:
    let v=speeds[i]
    if v<least or v<speeds[i-1] or v<=speeds[i+1]:continue
    var (a,b)=(i,i)
    while a>0 and speeds[a-1]>v/4 and speeds[a-1]<=v:dec a
    while b<speeds.high and speeds[b+1]>v/4 and speeds[b+1]<=v:inc b
    let hit=Burst(start:first+a.float64*step,peak:first+i.float64*step,stop:first+b.float64*step,speed:v)
    # Two peaks in one stroke are one stroke.
    if result.len>0 and hit.start<result[^1].peak:
      if v>result[^1].speed:result[^1]=hit
    else:result.add hit
