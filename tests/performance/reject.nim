import performance_score_lib
type
  Actor=enum left,right
  Axis=enum jaw,look

const scene=performance(Actor,Axis,100):
  after answer, question, 24
  mark question, 12
  drive left, jaw, answer, 5, 3, 8, 0.55, exclusive
doAssert scene.atMark("answer")==36

when defined(duplicate):
  const bad=performance(Actor,Axis,50):
    mark lipDown, 20
    mark lip_down, 30
elif defined(cycle):
  const bad=performance(Actor,Axis,50):
    after alpha, beta, 10
    after beta, alpha, 2
elif defined(dangling):
  const bad=performance(Actor,Axis,50):
    after alpha, beta, 10
elif defined(wrongActor):
  const bad=performance(Actor,Axis,50):
    mark alpha, 20
    drive jaw, look, alpha, 1, 0, 2, 1, exclusive
elif defined(wrongLane):
  const bad=performance(Actor,Axis,50):
    mark alpha, 20
    drive left, right, alpha, 1, 0, 2, 1, exclusive
elif defined(overrun):
  const bad=performance(Actor,Axis,50):
    mark alpha, 42
    drive left, jaw, alpha, 1, 5, 3, 1, exclusive
elif defined(badStrength):
  const bad=performance(Actor,Axis,50):
    mark alpha, 12
    drive left, jaw, alpha, 1, 0, 2, 1.2, exclusive
elif defined(conflict):
  const bad=performance(Actor,Axis,50):
    mark alpha, 12
    drive left, jaw, alpha, 1, 0, 2, 1, exclusive
    drive left, jaw, alpha, 2, 1, 3, 1, additive
elif defined(negative):
  const bad=performance(Actor,Axis,50):
    mark here, 2
    after earlier, here, -3
