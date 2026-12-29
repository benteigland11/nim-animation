## Reuse the shoulder study's walking clock, lens and stage.
import std/[os,strutils]
import sculpt/[recovery,wardroberack]
import ./collection, ./passage, ./principals, ./steady, ./regain, ./arm_pass

when isMainModule:
  let args=commandLineParams()
  if args == @["--rack"]:
    template choices(kind:typedesc)=
      for item in kind:stdout.write " ",item
      echo ""
    echo "top/trousers/shoes[/fabric[/fit]] or street/seed"
    echo "Additional pieces include jersey and trainers"
    choices(Look)
    choices(PantsId)
    choices(ShoesId)
    choices(ClothId)
    choices(FitId)
    echo "Optional +shirt/buttoned or +shirt/unbuttoned for field and chore"
    choices(ShirtId)
    echo "Optional @sleeves/legs[/headwear] after all layers. Short sleeves fit pullover blocks."
    choices(SleeveLength)
    choices(LegLength)
    choices(Headwear)
    echo "Set SHIRT_ARMS=1 for an inner sleeve inspection on a layered look."
    quit(0)
  if args.len<5:quit "lookbook folder actor width workers look|top/trousers/shoes[/fabric[/fit]] [frames]"
  let who=Player(parseInt(args[1]))
  let clothes=
    if args[4].startsWith("street/"):
      let seed=parseUInt(args[4][7..^1])
      if seed>high(uint32).uint:quit "Expected a 32-bit wardrobe seed"
      streetClothes(seed.uint32,who.ord)
    elif args[4]=="field" and getEnv("FIELD_CONTROL")=="1":fieldStandControl
    else:fromRack(args[4])
  let reveal=getEnv("SHIRT_ARMS")=="1"
  if reveal and clothes.innerShirt==ShirtPiece():
    quit "Sleeve inspection requires a shirt under the coat"
  let take=armPass(who,walkingIntent(manners[who]))
  let walker=steadyBody(who,take,frameCount=durationFrames).dressed(clothes)
  var renderArgs=args
  renderArgs.delete(4)
  renderReturn(who,walker,renderArgs,parseFloat(getEnv("ANGLE","-0.38")).float32,upperBody=getEnv("UPPER")=="1",
    showShirtArms=reveal)
