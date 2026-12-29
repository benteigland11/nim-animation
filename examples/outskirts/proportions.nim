## A blind comparison. Only the new structure field varies within a row.
import std/os
import ./adult, ./screen_test, ./mira, ./nell

when isMainModule:
  let args=commandLineParams()
  if args.len<5:quit "proportions DIR WIDTH SPP WORKERS wide|lights|take [FRAME ...]"
  template row(base:static[AdultFoundation],grade:static[Vec3]) =
    block:
      template column(label:string,s:static[FacialStructure]) =
        block:
          var options=args
          options[0]=args[0]/($base & "-" & label)
          newFace(faceDesign(structure=s,tint=grade),base).renderAudition(options)
      column("compact",miraDesign.structure)
      column("neutral",FacialStructure())
      column("long",nellDesign.structure)
  row(femaleAdult,vec3(0.59,0.52,0.49))
  row(originalAdult,vec3(1,1,1))
