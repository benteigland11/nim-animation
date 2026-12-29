import std/os
let root = thisDir() / "../.."
switch("path",root)
switch("path",root / "src")
for name in ["bp_reel_compiler_nim","data_clip_frame_index_nim","universal_reel_declarations_nim"]:
  switch("path",root / "cg" / name / "src")
