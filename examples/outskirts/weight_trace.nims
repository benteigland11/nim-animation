import std/os
let repo = thisDir() / "../.."
for lib in ["bp_performance_score_nim","data_performance_cues_nim","universal_cue_declarations_nim"]:
  switch("path",repo / "cg" / lib / "src")
