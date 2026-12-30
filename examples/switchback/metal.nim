import sculpt/[compose,auto_body,coachline,socketrail,landinggear,industrial]
from ../breakwater/foundry import bar,strip,casework,carbon,alloy,joint,brass,nickel,dark,rx,ry,rz,dial,line,stud,piston,beam,part,cowl,casque,shieldStock,fairing,ice,tail,amber
from ../ford_gt/forge import blade,spar,wedge,spur,iron,steel,burnt,mill,recess,gearFace,socket
export compose, auto_body, coachline, socketrail, landinggear,industrial
export bar,strip,casework,carbon,alloy,joint,brass,nickel,dark,rx,ry,rz,dial,line,stud,piston,beam,part,cowl,casque,shieldStock,fairing,ice,tail,amber
export blade,spar,wedge,spur,iron,steel,burnt,mill,recess,gearFace,socket
let
  ink* = enamelHex("#0A2B57",0.52,0.15,coat=1,coatRoughness=0.049).coachPaint
  deep* = enamelHex("#081D38",0.62,0.2,coat=0.9,coatRoughness=0.078).coachPaint
  satin* = enamelHex("#BBCDE1",0.8,0.214,coat=0.84).brushedStock
  window* = enamelHex("#06101A",0.22,0.066,coat=1,coatRoughness=0.028)
  lamp* = enamelHex("#C9EDFF",0.42,0.12,glow=vec3(2.4,3.68,5.1))
  gold* = enamelHex("#FEA01B",0.58,0.23)
func shift*(p:Vec3):Pose=moveBy(p[0],p[1],p[2])
func ph*(t,a,b:float32):float32=smoothstep(a,b,t)
func wave*(t,a,b,c:float32):float32=ph(t,a,b)-ph(t,b,c)
func pointOn*(p:Pose,x,y,z:float32):Vec3=p.apply(localPoint(x,y,z)).rawVec3
