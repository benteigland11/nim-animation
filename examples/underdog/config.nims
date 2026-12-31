include "../performance/config.nims"
# 2520 by 1080, with enough shutter slices that the fastest frames blur without stripes.
switch("define","fullWide=1260")
switch("define","fullHigh=540")
switch("define","fullSlices=32")
# In tenths of a sensor pixel. At 30 thin bright edges showed as rows of stripes in a slow pan.
switch("define","fullStep=15")
