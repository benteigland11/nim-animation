import sculpt/[sleeve_bank,forms]

let stock=sleeveStock()
doAssert stock.wrapU and stock.wrapV
for vertex in stock.vertices:
  let v=vertex.rawVec3
  doAssert length(vec3(v[0],0,v[2]))>=boreRatio-0.00001
for n in 2..12:
  let bank=sleeveBank(n,0.09,0.19,0.07)
  for j in 1..<n:
    doAssert bank.sleeveRadius(j)*1.006 < bank.sleeveRadius(j-1)*boreRatio
  for d in [0.12'f32,0.19,0.25,bank.maxReach]:
    let feed=bank.sleeveFeed(d)
    doAssert feed.step>=0 and feed.step<=bank.length-bank.engagement+0.000001
    doAssert abs(feed.base+feed.step*float32(n-1)+bank.length-d)<0.000001
  for d in [0.11'f32,bank.maxReach+0.001]:
    try:
      discard bank.sleeveFeed(d)
      doAssert false
    except ValueError:discard
echo "PASS hollow telescoping stock, socket depth, engagement and end stops"
