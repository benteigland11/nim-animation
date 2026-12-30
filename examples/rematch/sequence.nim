## The edit. One fight, one clock, seven shots, all from the same side of the road.
## Everything plays at true speed, so nothing hangs in the air. Only the last blow
## is stretched, for an instant, as it arrives.
import sculpt/actionscore
export actionscore

type FightView* = enum waiting,charge,clinch,answer,reel,sentence,aftermath
const
  fight* = actionScore(24):
    shot waiting:
      beat approach,28
    shot charge:
      beat run,90
    shot clinch:
      beat locked,82
    shot answer:
      beat exchange,77
    shot reel:
      beat haymaker,103
    shot sentence:
      ramp fists,46,26,5
    shot aftermath:
      beat stand,95
  timeline* = fight.plan
