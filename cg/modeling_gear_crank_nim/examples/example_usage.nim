import gear_crank_lib
let reducer=gearCrank(24,36,3,12,65)
echo reducer.crankAt(0.75,0,0).slider
echo spurOutline(36,3).len, " profile vertices"
