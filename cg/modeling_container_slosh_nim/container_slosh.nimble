# Package
version       = "1.0.0"
author        = "Widget Author"
description   = "Pure 3D inertial liquid slosh solver and conforming free-surface mesh generator for axisymmetric vessels."
license       = "MIT"
srcDir        = "src"

# Dependencies
requires "nim >= 2.0.0"

# Tasks
task test, "run tests":
  for f in listFiles("tests"):
    if f.endsWith(".nim"):
      exec "nimble c -r --path:src " & f
