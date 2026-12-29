import std/os
let root=thisDir() / "../.."
switch("path",root / "src")
switch("path",root)
for name in ["modeling_glottal_pulse_nim","modeling_acoustic_tube_nim","bp_tract_voice_nim"]:
  switch("path",root / "cg" / name / "src")
