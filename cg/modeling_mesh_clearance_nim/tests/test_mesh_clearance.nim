import std/[unittest, math, random]
import mesh_clearance_lib

type Vertex = array[3,float32]
const
  one = [[0'i32,1,2]]
  base: array[3,Vertex] = [[0'f32,0,0],[4'f32,0,0],[0'f32,4,0]]

suite "Mesh surface clearance":
  test "projection onto interior and face winding":
    let tip: array[3,Vertex] = [[1'f32,1,2],[1'f32,2,3],[2'f32,1,3]]
    let gap = meshClearance(base,[[0'i32,2,1]],tip,one)
    check gap.distance == 2
    check gap.pointA == [1.0,1,0]
    check gap.pointB == [1.0,1,2]
  test "skew closest edges, zero length segments and coplanar crossing":
    let a: array[3,Vertex] = [[-1'f32,0,0],[1'f32,0,0],[1'f32,0,0]]
    var b: array[3,Vertex] = [[0'f32,-2,1],[0'f32,3,1],[0'f32,3,1]]
    check meshClearance(a,one,b,one).distance == 1
    for v in b.mitems: v[2] = 0
    check meshClearance(a,one,b,one).distance < 1e-12
    check abs(meshClearance([[3'f32,2,0]],[[0'i32,0,0]],a,one).distance-sqrt(8.0)) < 1e-12
  test "triangle piercing and coplanar overlap":
    let spike: array[3,Vertex] = [[1'f32,1,-1],[1'f32,1,1],[2'f32,1,1]]
    check meshClearance(spike,one,base,one).distance == 0
    check meshClearance(base,one,base,one).distance == 0
  test "index search agrees with exhaustive pairs, including reverse order":
    var rng = initRand(49)
    proc vertex(rng: var Rand, offset: float32): Vertex =
      [offset+rng.rand(1.0).float32,rng.rand(1.0).float32,rng.rand(1.0).float32]
    for trial in 0..<24:
      var a,b: seq[Vertex]
      var faces: seq[array[3,int32]]
      for i in 0'i32..<17:
        faces.add [3*i,3*i+1,3*i+2]
        for k in 0..2:
          a.add vertex(rng,0)
          b.add vertex(rng,1.2)
      let short = faces[0..10]
      let got = meshClearance(a,short,b,faces)
      var expected = Inf
      for f in short:
        for g in faces: expected = min(expected,meshClearance(a,[f],b,[g]).distance)
      check abs(got.distance-expected)<1e-12
      check meshClearance(a,[short[got.faceA]],b,[faces[got.faceB]]).distance == expected
      let back = meshClearance(b,faces,a,short)
      check got.pointA == back.pointB and got.pointB == back.pointA
  test "invalid input cannot be hidden by a zero gap":
    expect ValueError: discard meshClearance(base,[],base,one)
    expect ValueError: discard meshClearance(base,one,base,[one[0],[0'i32,1,3]])
    expect ValueError: discard meshClearance(base,one,base,[[0'i32,1,-1]])
    var invalid = base
    invalid[0][0] = NaN
    expect ValueError: discard meshClearance(invalid,one,base,one)

suite "Point on a moving triangle":
  test "interior, edge, corner and degeneracies":
    let a=base[0]
    let b=base[1]
    let c=base[2]
    check nearestWeights([1'f32,1,9],a,b,c)==[0.5'f32,0.25,0.25]
    check nearestWeights([3'f32,3,1],a,b,c)==[0'f32,0.5,0.5]
    check nearestWeights([-1'f32,5,0],a,b,c)==[0'f32,0,1]
    check nearestWeights([2'f32,1,0],a,b,b)==[0.5'f32,0.5,0]
    check nearestWeights(b,a,a,a)==[1'f32,0,0]
    expect ValueError:discard nearestWeights([Inf.float32,0,0],a,b,c)

suite "Self proximity":
  test "touching and piercing, isolated boundaries and shared indices":
    let points= @base & @[[1'f32,1,-1],[1'f32,1,1],[2'f32,1,1],
                          [0'f32,0,0.25],[4'f32,0,0.25],[0'f32,4,0.25]]
    let ids=[[0'i32,1,2],[3'i32,4,5],[6'i32,7,8]]
    let hits=closePairs(points,ids,0)
    check hits.len==2
    for h in hits:
      check h.distance==0 and h.faceA<h.faceB
    check closePairs(points,ids,0.25).len==3
    check closePairs(points,[[0'i32,1,2],[0'i32,4,5]],1).len==0
    for invalid in [-1'f32,Inf.float32,NaN.float32]:
      expect ValueError:discard closePairs(points,ids,invalid)
    expect ValueError:discard closePairs(points,[[0'i32,1,9]],0)
  test "hierarchy agrees with exhaustive disjoint pairs":
    var rng=initRand(937)
    var p:seq[Vertex]
    var f:seq[array[3,int32]]
    for i in 0'i32..<33:
      for k in 0..2:
        p.add [rng.rand(3.0).float32,rng.rand(3.0).float32,rng.rand(3.0).float32]
      f.add [3*i,3*i+1,3*i+2]
    let hits=closePairs(p,f,0.03125)
    var seen:array[33,array[33,bool]]
    for h in hits:
      check not seen[h.faceA][h.faceB]
      seen[h.faceA][h.faceB]=true
    for i in 0..<f.len:
      for j in i+1..<f.len:
        check seen[i][j]==(meshClearance(p,[f[i]],p,[f[j]]).distance<=0.03125)

suite "Prepared contact queries":
  test "random margins agree with nearest surface in both directions":
    var rng=initRand(817)
    var faces:seq[array[3,int32]]
    for j in 0'i32..8:faces.add [3*j,3*j+1,3*j+2]
    for i in 0..31:
      var left,right:seq[Vertex]
      for j in 0..26:
        left.add [rng.rand(1.0).float32,rng.rand(1.0).float32,rng.rand(1.0).float32]
        right.add [rng.rand(1.0).float32+i.float32/20,rng.rand(1.0).float32,rng.rand(1.0).float32]
      let a=contactSurface(left,faces)
      let b=contactSurface(right,faces)
      let nearest=meshClearance(left,faces,right,faces)
      for d in [0.0,1e-7,0.125,0.5]:
        var hit:Clearance
        let found=a.firstContact(b,d,hit)
        check found==(nearest.distance<=d)
        if found:
          check hit.distance<=d
          check meshClearance(left,[faces[hit.faceA]],right,[faces[hit.faceB]]).distance<=d
        else:
          check hit.faceA == -1 and hit.distance==Inf
        check b.firstContact(a,d,hit)==found
  test "touch, inclusive boundary, degenerate, invalid input":
    let a=contactSurface(base,one)
    let tip=contactSurface([[1'f32,1,1]],[[0'i32,0,0]])
    var hit:Clearance
    check a.firstContact(a,0,hit)
    check a.firstContact(tip,1,hit) and hit.distance==1
    check not a.firstContact(tip,0.99,hit)
    for limit in [-1.0,NaN,Inf]:
      expect ValueError:discard a.firstContact(tip,limit,hit)
    expect ValueError:discard contactSurface(base,[])
    expect ValueError:discard a.firstContact(nil,0,hit)

suite "Continuous surface clearance":
  func slide(z:float32):array[3,Vertex] =
    result=base
    for p in result.mitems:p[2]=z
  let plane=sweptSurface(base,base,one)
  test "instantaneous pass at one third, including both directions":
    let tool=sweptSurface(slide(-1),slide(2),one)
    var hit:SweepHit
    check sweepContact(tool,plane,1e-7,hit)
    check abs(hit.sample-1.0/3)<1e-6
    check hit.pair.faceA==0 and hit.pair.faceB==0
    check sweepContact(plane,tool,0,hit)
    check not hit.witnessed and hit.first<=1.0/3 and hit.last>=1.0/3
    check not sweepContact(tool,plane,0,hit,first=0.34)
    check not sweepContact(tool,plane,0,hit,last=0.33)
    check sweepContact(tool,plane,0,hit,maxDepth=0) and not hit.witnessed
  test "matching motion, coplanar slide and grazing end stop":
    var hit:SweepHit
    let moving=sweptSurface(slide(-2),slide(2),one)
    let other=sweptSurface(slide(-1),slide(3),one)
    check not sweepContact(moving,other,0.99,hit)
    check sweepContact(moving,other,1,hit) and hit.witnessed
    let stop=sweptSurface(slide(1),base,one)
    check sweepContact(stop,plane,0,hit,first=1,last=1) and hit.witnessed
    var a,b=base
    for p in a.mitems:p[0]-=7
    for p in b.mitems:p[0]+=7
    check sweepContact(sweptSurface(a,b,one),plane,0,hit) and hit.witnessed
    expect ValueError: discard sweepContact(plane,plane,0,hit,first=0.6,last=0.5)
    expect ValueError: discard sweptSurface(base,base[0..1],one)

  test "swept hierarchy finds a single moving face among stationary leaves":
    var a,b:seq[Vertex]
    var faces:seq[array[3,int32]]
    for i in 0..11:
      let k=i.int32*3
      faces.add [k,k+1,k+2]
      for p in slide(1+i.float32):
        a.add p
        b.add (if i==7:[p[0],p[1],-2'f32] else:p)
    var hit:SweepHit
    check sweepContact(sweptSurface(a,b,faces),plane,1e-5,hit)
    check hit.pair.faceA==7 and abs(hit.sample-0.8)<1e-5
    check not sweepContact(sweptSurface(a,b,faces),plane,0,hit,last=0.75)
