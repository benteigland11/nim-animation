include "../film/config.nims"
for widget in ["bp_performance_score_nim","universal_cue_declarations_nim","data_performance_cues_nim"]:
  switch("path",root / "cg" / widget / "src")
when defined(proceduralVoices):
  for widget in ["modeling_glottal_pulse_nim","modeling_acoustic_tube_nim","bp_tract_voice_nim"]:
    switch("path",root / "cg" / widget / "src")
