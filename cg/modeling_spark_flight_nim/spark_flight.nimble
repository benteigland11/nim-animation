# Package
version = "0.1.0"
author = "Widget Author"
description = "Hot metal spark flights with drag, bounces, cooling and bursts"
license = "MIT"
srcDir = "src"

# Dependencies
requires "nim >= 2.0.0"

# Tasks
task test, "run tests":
  for f in listFiles("tests"):
    if f.endsWith(".nim"):
      exec "nimble c -r --path:src " & f
