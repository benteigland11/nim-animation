## A compact, independently editable plan. Forward references are legal.
import sculpt/bodyplan

const trainingRig* = humanAnatomy:
  limit lumbarFlex, -28, 55
  limit lateralBend, -30, 30
  limit spinalTwist, -40, 40
  limit clavicleLift, -15, 24
  limit shoulderFlex, -55, 145
  limit elbowFlex, 0, 145
  limit hipFlex, -38, 124
  limit kneeFlex, 0, 145
  pair rectus, pelvisFront, chest, curl, 24, 0.25
  anchor pelvisFront, pubic, 1, 18
  anchor chest, ribMargin, 2, 12
  tissue 11, 1900, 32

when isMainModule:
  for route in trainingRig.routes:
    echo route.name," side ",route.side," wrapped nodes ",route.via
