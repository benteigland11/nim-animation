## The edit. One fight, one clock, seven long shots, all from the east side of the road and
## all of it at true speed. The camera travels instead of cutting: one shot goes from the
## road to a crane and back, so the fight stays whole and there is time to look at it.
import sculpt/actionscore
export actionscore

type FightView* = enum over,opens,beneath,ride,thrown,last,leaves
when defined(busy):
  const fight* = actionScore(24):
    shot over:
      beat late,74
    shot opens:
      beat open,45
    shot beneath:
      beat dodge,113 # He throws a cab at it. We stay until that is past us.
    shot ride:
      beat climb,106 # From the push of its jump, so the whole leap is in one picture.
    shot thrown:
      beat tumble,93
      beat trip,61 # It is round and at him sooner.
    shot last:
      beat stand,180 # Out from under him, and up on its feet beside us.
    shot leaves:
      beat gone,155
else:
  const fight* = actionScore(24):
    shot over:
      beat late,74
    shot opens:
      beat open,45
    shot beneath:
      beat dodge,108
    shot ride:
      beat climb,111
    shot thrown:
      beat tumble,93
      beat trip,76
    shot last:
      beat stand,166
    shot leaves:
      beat gone,155
const timeline* = fight.plan
