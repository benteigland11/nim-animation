## Explicit sandbox for shot experiments. Even a standard capture in this
## build is marked development so it cannot resume a production sequence.
when not defined(sculptDevelopment):
  {.error: "Use -d:sculptDevelopment for experiments, or import sculpt/production".}
import ./production
from ./finalrender import nativeDelivery
from ./cinema import refineSubject, eyeLight
from ./cinema import FocusBand, focusBand, portraitBand, holdFocus
export FocusBand, focusBand, portraitBand, holdFocus
import ./cheeks
export production, nativeDelivery, refineSubject, eyeLight, cheeks
from ./speech import expressiveSpeech
from ./actorplan import settledPlan, dialoguePlan, Temperament
from ./actorplan import ActorProfile, actorProfile, withTemperament, Emotion, EmotionCue, feeling, during
export expressiveSpeech, settledPlan, dialoguePlan, Temperament
export ActorProfile, actorProfile, withTemperament, Emotion, EmotionCue, feeling, during

from ./surface import material,dualSurface,withSurface
export material,dualSurface,withSurface
import ./render_device
export render_device
from ./denoise import hipDenoise
export hipDenoise
