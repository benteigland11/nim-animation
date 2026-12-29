## Shared acting baselines for The Unasked. Scene states belong to the shot.
import sculpt/development
import ./[players,tovin]

let
  corinProfile* = actorProfile(castList[corinDace].role.identityKey)
  tovinProfile* = actorProfile(tovinRell.role.identityKey)
  valeProfile* = actorProfile(castList[edrinVale].role.identityKey)
