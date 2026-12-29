## Ticket G5-CACHE public API (SPEC §11).
## NimVM bake economics experiment, content-addressed atomic disk cache,
## and 5-row incremental invalidation matrix.
## Pure Nim stdlib, zero GL deps, zero mutable globals.
import ./sha256
import ./bake
import ./store
import ./matrix

export sha256
export bake
export store
export matrix
