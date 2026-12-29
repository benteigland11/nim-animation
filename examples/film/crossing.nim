## An alternate short assembled from four studies. The feature script stays intact.
import sculpt/feature
import ../cafe/you_quit_film

proc crossing*(voices:openArray[RecordedLine]):auto =
  screenplay("One More Morning", 24):
    company:
      Corin as perceptive
      Tovin as guarded
      Vale as stern

    act "The commute":
      scene approach, "The morning train":
        exterior "Outskirts ridge", morning
        action "A train crosses the stone arches. The city is already at work."
        finish 144

      scene booth, directorsReading, voices

    act "The crossing":
      scene call, "The last call":
        interior "Crew prep bay", evening
        featuring Tovin
        action "The screen goes dark. Tovin waits a moment before he turns."
        finish 60

      scene orbit, "The view":
        interior "Ship viewport", night
        featuring Tovin
        action "Tovin looks up. The Moon comes into focus beyond the blue limb."
        finish 60

func shortCut*(plan:FilmPlan):FilmPlan =
  plan.reviewCut([whole("approach"),onlyShot("booth",9),whole("call"),whole("orbit")])

when isMainModule:
  import std/[json,os,strutils]
  if paramCount()!=1:quit "crossing TIMING.json",2
  const source=staticRead("crossing.nim").split("when isMainModule:")[0]
  let film=crossing(recordedLines(parseFile(paramStr(1)).getElems))
  let short=film.plan.shortCut()
  echo pretty(%*{"film":film.plan.editList(),"review":short.editList(),
                 "boothCuts":film.scenes.booth.tracks.cuts,
                 "source":source})
