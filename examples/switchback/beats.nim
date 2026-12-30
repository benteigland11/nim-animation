import sculpt/story
const plan* = story("Switchback", want="Take the inside line", obstacle="The turn closes faster than the tires can steer",
  question="Can he use the street itself to pivot?", beats=[
    beat("approach",3.25,"A blue coupe runs from shadow into the open avenue. The spoiler lifts.",
      size=wide,place="Eighth Avenue",tension=0.22,mood=0.22,hold=1.6,
      light=light("sun between towers",side=75,height=42,level=0.58,ratio=2.6,warmth=0.18)),
    beat("release",2.25,"The nose splits. The rear tires stay down as the lamps rise apart.",but,
      cut=false,size=wide,tension=0.62,mood=0.1,action=1.9),
    beat("catch",2.0,"He drops one hand to the road and skates through a shower of sparks.",so,
      cut=false,size=wide,tension=0.96,mood=0.4,turn=true,action=1.2,hold=0.8,allows= @["TURN_FAR"],
      light=light("sun between towers",side=75,height=42,level=0.7,ratio=2.6,warmth=0.18)),
    beat("exit",3.5,"He lifts the hand. The eyes find the next block as the last cheek plates lock.",so,
      cut=false,size=close,tension=0.34,mood=0.75,action=1.7,hold=1.5)]).approved
when isMainModule: plan.report
