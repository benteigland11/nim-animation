## The edit. One fight, one clock, seven long shots, all from the east side of the road and
## all of it at true speed. The camera travels instead of cutting: one shot goes from the
## road to a crane and back, so the fight stays whole and there is time to look at it.
import sculpt/actionscore
export actionscore

type FightView* = enum over,opens,beneath,ride,thrown,last,leaves
const
  fight* = actionScore(24):
    shot over:
      beat late,74
    shot opens:
      beat open,45
    shot beneath:
      beat dodge,(when defined(busy):126 else:108) # In traffic he throws a cab at it, and we stay for that.
    shot ride:
      beat climb,(when defined(busy):93 else:111)
    shot thrown:
      beat tumble,93
      beat trip,(when defined(busy):75 else:76) # In traffic it is round and at him sooner.
    shot last:
      beat stand,166
    shot leaves:
      beat gone,155
  timeline* = fight.plan
