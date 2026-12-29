import std/unittest
import fountain_anchors_lib
suite "scenes":
  test "moving anchors":
    let text = "# ACT\nEXT. SKY\n[[note]]\nLight.\nEXT. SKY\nDark."
    let a = Anchor(id:"day",act:"ACT",heading:"EXT. SKY",excerpt:"Light.")
    check indexScript(text).resolve(a).line==4
    check indexScript("\n" & text).resolve(a).line==5
    expect ValueError: discard indexScript(text & "\nLight.").resolve(a)
    expect ValueError: discard indexScript("").resolve(a)
    expect ValueError: discard indexScript("[[early]]")
