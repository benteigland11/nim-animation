## Corin, V3 line 218. One sample equals one film tick.
import tract_voice_lib, ./areas
export tract_voice_lib, areas

const
  rate* = 48000
  walls* = Boundaries(inlet:0.976,outlet: -0.983,carry:0.996)
  wordWalls* = Boundaries(inlet:0.885,outlet: -0.973,carry:0.993)
  seed* = 19271'u32

func pose*[N:static int](area:array[N,float64],hz,effort:float64,
    jaw=0.0,seal=0.0,rounding=0.0,spread=0.0,friction=0.0,brightness=0.0,
    openness=0.62,breath=0.0,instability=0.0,contact=0.0):Gesture[N] =
  result=Gesture[N](areas:area,jaw:jaw,seal:seal,rounding:rounding,spread:spread,
    pressure:max(seal,contact*contact*contact),friction:friction,brightness:brightness,excitation:Excitation(hz:hz,effort:effort,
    openness:openness,breath:breath,instability:instability))
  # Tongue tip contact near the alveolar ridge and lip compression.
  result.areas[N-4]*=1-0.998*contact
  result.areas[N-1]*=(1-0.985*seal)*(1-0.62*rounding)*(1+0.24*jaw+0.2*spread)

template word(pitchScale,level,open,air,inflection:static float64):untyped =
  block:
    func say(area:array[24,float64],hz,gain,jaw:float64,seal=0.0,rounding=0.0,
             spread=0.0,hiss=0.0,bright=0.0,contact=0.0,accent=0.0):Gesture[22] =
      pose(resampleAreas[22](area),(hz+inflection*accent)*pitchScale,gain*level,jaw,seal,rounding,
           spread,hiss*level,bright,open,air,0.48,contact)
    utterance(22,rate):
      key rest,       0, say(neutralArea,151,0,0)
      key prepare, 3888, say(ooArea,142,0,0,seal=1)
      key preVoice,5904, say(ooArea,144,0.31,0,seal=0.79)
      key holdB,   7488, say(ooArea,147,0.35,0,seal=0.77)
      key releaseB,7968, say(ooArea,156,0.56,0.10,seal=0.02,hiss=0.21)
      key partB,   8448, say(uhArea,162,0.62,0.22)
      key stress, 10080, say(uhArea,184,0.67,0.49)
      key vowel,  13680, say(uhArea,178,0.61,0.46)
      key closeD, 15360, say(uhArea,166,0.53,0.23,rounding=0.21,contact=0.4)
      key stopStart,16800, say(ihArea,164,0.15,0.11,rounding=0.25,contact=1)
      key stopD,  17856, say(ihArea,161,0.17,0.09,rounding=0.38,contact=1)
      key burstJ, 18480, say(ihArea,158,0.4,0.11,rounding=0.36,hiss=0.72,bright=0.16,contact=0.8)
      key hissJ,  21456, say(ihArea,154,0.41,0.14,rounding=0.24,hiss=0.54,bright=0.18,contact=0.63)
      key vowelI, 23520, say(ihArea,149,0.62,0.24,spread=0.12,accent=0.6)
      key lift,   26928, say(ihArea,140,0.47,0.21,spread=0.09,accent=1.0)
      key closeT, 28704, say(ihArea,128,0,0.08,contact=1)
      key holdT,  30624, say(ihArea,123,0,0.08,contact=1)
      key burstT, 30864, say(ihArea,123,0,0.12,hiss=0.22,bright=1.0,contact=0.31)
      key airT,   31824, say(ihArea,123,0,0.13,hiss=0.12,bright=0.78)
      key trail,  34080, say(ihArea,123,0,0.09)
      key settle, 40800, say(neutralArea,123,0,0)
      key endRest,48000, say(neutralArea,123,0,0)

const
  direct* = word(1.0,1.0,0.63,0.37,0.0)
  guarded* = word(0.84,0.77,0.79,0.94,-15.0)
  urgent* = word(1.19,1.12,0.54,0.12,52.0)
