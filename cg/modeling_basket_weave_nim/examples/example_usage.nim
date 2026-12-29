import basket_weave_lib
let l = loom()
for b in Band:
  echo b," ",l.count(b)," strands, first midpoint ",l.centre(b,0,0.5)
