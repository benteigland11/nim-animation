import ./[foundry,banks]
export banks

proc scales*(a:var Sculpture,m:Mount,bank:FoldBank,u:float32,paint,edge:Finish,
             stripe=0) =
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
