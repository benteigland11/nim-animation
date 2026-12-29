import std/strutils
import ../../src/sculpt/[api,forms,storefront]

type Goods = enum jar, cup
const
  jars = rowOf(jar,metres(-0.4),metres(0.2),2)
  cups = rowOf(cup,metres(0.35),metres(0.1),2)
  shelf = shelfPlan(metres(1),[jars,cups])
static:
  doAssert not compiles(shelfPlan(metres(1),[jars,jars]))
  doAssert not compiles(shelfPlan(metres(0.8),[cups]))
  doAssert not compiles(shelfPlan(metres(1),[rowOf(jar,metres(0),metres(0),1)]))

let origin = root().child("display",moveBy(3,1,2)*yaw(radians(Turn/4)))
let live = checkedShelf(metres(1),[jars,cups])
doAssert live == shelf
var seen = 0
for (kind, index, place) in shelfPlaces(origin,shelf):
  let mark = place.worldPoint(localPoint(0,0,0))
  doAssert abs(mark.z-[2.4'f32,2.2,1.65,1.55][seen]) < 0.00001
  doAssert kind == [jar,jar,cup,cup][seen] and index == seen mod 2
  inc seen
doAssert seen == 4
var art:Sculpture
let paint = enamel(vec3(0.4,0.3,0.2))
let palette = ShopFinishes(masonry:paint,casing:paint,pane:paint,canvas:paint,stripe:paint)
try:
  art.shopfront(origin,metres(1),metres(2),metres(0.5),palette,stripes=0)
  doAssert false
except ValueError: discard
doAssert art.pieces.len == 0
art.shopfront(origin,metres(2),metres(2),metres(0.8),palette,3,5)
var hems, slopes = 0
for part in art.pieces:
  if "/valance" in part.id.string:
    inc hems
    let p = origin.localize(apply(part.toWorld,localPoint(0,0,0)))
    doAssert abs(p.z-0.8)<1e-5 and abs(p.y-1.62)<1e-5
  if "/awning" in part.id.string:
    inc slopes
    let p = origin.localize(apply(part.toWorld,localPoint(0,0,0.5)))
    doAssert abs(p.z-0.8)<1e-5 and abs(p.y-1.62)<1e-5
doAssert hems==5 and slopes==hems
var bare:Sculpture
bare.shopfront(origin,metres(2),metres(2),metres(0),palette)
doAssert bare.pieces.len == art.pieces.len-10
echo "PASS shelf intervals, rotated mounts, awning and valance alignment"
