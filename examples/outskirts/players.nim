## Reusable close-up cast for The Unasked. Head origin at the crown, +Z forward.
import ./principals
import sculpt/eyewear
export Player,vale,corin,solt,castList

# The café and street scenes share the same fitted costume and head rig.
let fittings=block:
  var frames:array[Player,SpectacleFit]
  for actor in Player:frames[actor]=fitSpectacles(castList[actor].role)
  frames

proc spectacles*(art:var Sculpture,site:Mount) =
  art.wearSpectacles(site,fittings[edrinVale])

proc addCastHead*(art:var Sculpture,mount:Mount,actor:Player,emotion:Expression,
                  mark:Point[World],readingGlasses=false,teeth=true,
                  optics=projectedIris,fineHair=true) =
  art.addCastHead(mount,castList[actor],emotion,mark,teeth,optics,fineHair=fineHair)
  if readingGlasses:art.wearSpectacles(mount,fittings[actor])
