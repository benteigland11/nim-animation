# Package
version = "1.0.0"
author = "Widget Author"
description = "Momentum & Catch Choreography (Nim)"
license = "MIT"
srcDir = "src"

# Dependencies
requires "nim >= 2.0.0"

# Tasks
task test, "run tests":
  for f in listFiles("tests"):
    if f.endsWith(".nim"):
      exec "nimble c -r --path:src " & f
