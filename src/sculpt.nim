## Public shot-authoring entry point. No imports from examples or project scenes.
import sculpt/stride
export stride
import sculpt/[effects, cinema, dynamics, breakup, surface, subdiv, anatomy, groom, face, handrig]
export effects, cinema, dynamics, breakup, surface, subdiv, anatomy, handrig
# Preserve the cable type in existing shots while exposing both strand types.
export groom except Strand
export face except Strand
type HairStrand* = groom.Strand
import sculpt/[acting, coiffure, dentition, terrain]
export acting except Strand
export coiffure, dentition, terrain
