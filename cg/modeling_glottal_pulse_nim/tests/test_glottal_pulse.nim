import std/unittest
import glottal_pulse_lib
suite "glottal flow":
  test "period and silence":
    var p=source(48000,3)
    let e=Excitation(hz:125,effort:1,openness:0.6)
    var cycles=0
    var previous=0.0
    for i in 0..<48000:
      let v=p.flow(e)
      if v>0.1 and previous<=0.1: inc cycles
      previous=v
    check cycles==125
    check p.flow(Excitation(hz:100,openness:0.7,breath:1))==0
  test "reproducible variation":
    var a=source(48000,37)
    var b=a
    var c=source(48000,39)
    let e=Excitation(hz:150,effort:0.8,openness:0.5,instability:0.5,breath:0.2)
    var changed=false
    for i in 0..<1200:
      let f=a.flow(e)
      check f==b.flow(e)
      if f!=c.flow(e): changed=true
    check changed
  test "reject invalid sources":
    expect ValueError: discard source(0,1)
    expect ValueError: discard source(48000,0)
    expect ValueError: check(Excitation(hz:30000,openness:0.4),48000)
    expect ValueError: check(Excitation(hz:120,openness:NaN),48000)
  test "closure, leak and softness are independent":
    var p=source(48000,42)
    let e=Excitation(hz:150,effort:0.7,openness:0.6)
    var soft=e
    soft.softness=1
    var fast=e
    fast.closure=1
    var leaking=e
    leaking.leak=1
    var q=p
    var r=p
    var s=p
    for i in 0..250:
      let a=p.flow(e)
      let b=q.flow(soft)
      let c=r.flow(fast)
      let d=s.flow(leaking)
      if i==175: check b<a and c>a
      if i==220: check a==0 and d>0
    soft.softness=1.1
    expect ValueError: discard q.flow(soft)
  test "integrated LF shape stays bounded at control extremes and wraps at rest":
    for openness in [0.2,0.63,0.95]:
      for softness in [0.0,0.5,1.0]:
        for closure in [-1.0,0.2,1.0]:
          var p=source(48000,39)
          let e=Excitation(hz:93.75,effort:1,openness:openness,softness:softness,closure:closure)
          var peak=0.0
          var previous=0.0
          for i in 0..1024:
            let x=p.lfFlow(e)
            check x in -1e-8..1.000001
            if i mod 512==0:check abs(x)<1e-9
            check abs(x-previous)<0.13
            peak=max(x,peak)
            previous=x
          check peak>0.995
  test "LF seeded cycle changes replay with silence and validation":
    var p=source(48000,42)
    var q=p
    var e=Excitation(hz:140,effort:0.7,openness:0.55,breath:0.5,instability:0.7)
    for i in 0..4000:
      if i==2000:e.softness=0.6
      check p.lfFlow(e)==q.lfFlow(e)
    e.effort=0
    check p.lfFlow(e)==0
    e.openness=1
    expect ValueError:discard p.lfFlow(e)
