import performance_score_lib
type
  Actor=enum speaker,listener
  Lane=enum nod,blink
const study=performance(Actor,Lane,120):
  mark start, 12
  after response, start, 8
  drive listener, nod, response, 5, 2, 6, 0.75, exclusive
doAssert study.sampleAt(listener,25)[nod]==0.75
