import ./[foundry,banks]
import ./services
export banks

proc scales*(a:var Sculpture,m:Mount,bank:FoldBank,u:float32,paint,edge:Finish,
             stripe=0,vent=0'f32) =
  let w=bank.size[0]
  let h=bank.size[1]
  let d=bank.size[2]
  for i,leaf in bank.foldAt(u):
    let b=m.child("leaf" & $i,leaf.pose)
    let mat=if stripe>0 and i mod stripe==0:chalk else:paint
    a.panel(b,mat,0,0,-0.08*d,w,h,0.84*d)
    a.strip(b,edge,0,0.363*h,0.415*d,0.784*w,0.112*h,0.158*d)
    if w>0.3:
      for s in [-1'f32,1'f32]:
        a.strip(b,carbon,s*w*0.402,0,0.411*d,w*0.038,h*0.54,0.158*d,rz(s*7))
    # Stay below the original edge strip (0.494 d), inside the folding test.
    if w>=0.34 or bank.count==18:
      # Pressure can arrive after the leaf has seated. Split the feed
      # along the bank so adjacent louvers never start as a single slab.
      let delay=0.46*i.float32/max(1,bank.count-1).float32
      let stroke=phase(vent,delay,delay+0.54)
      let radial=w<0.1
      let site=b.child("matrix",moveBy(0,-0.042*h,0.34*d)*rz(if radial:90'f32 else:0'f32))
      if radial:
        a.coolerCore(site,service,h*0.74,w*0.59,d*0.159,stroke)
      else:
        a.coolerCore(site,service,w*(if i mod 3==1:0.43'f32 else:0.692'f32),h*0.58,d*0.159,stroke)
