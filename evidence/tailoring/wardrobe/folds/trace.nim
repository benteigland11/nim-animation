import std/[os,strutils]
import sculpt/[wardroberack,recovery]
import examples/outskirts/[collection,passage,principals,arm_pass,steady,regain]
let who=edrinVale
let free=steadyBody(who,armPass(who,walkingIntent(manners[who])),frameCount=durationFrames)
let rig=free.dressed(fromRack(paramStr(1)))
echo "look,frame,panel,column,row,relief_mm"
for n in 52..79:
  var art:Sculpture
  art.addWalker(who,Tick(n*2000),rig)
  for item in art.pieces:
    let name=item.id.string.split('/')[^1]
    if name notin ["sleeve-1","sleeve1","shirtBody"]:continue
    let shirt=name=="shirtBody"
    let width=if shirt:160 else:84
    for col in (if shirt: @[0,4,156] else: @[0,7,14,21,28,35,42,49,56,63,70,77]):
      let profile=item.mesh.foldProfile(width,col)
      for row in (if shirt:30 else:50)..(if shirt:98 else:99):
        echo paramStr(1),",",n,",",name,",",col,",",row,",",1000*profile[row-4]
