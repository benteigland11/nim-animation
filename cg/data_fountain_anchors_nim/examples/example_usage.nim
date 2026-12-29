import fountain_anchors_lib
let script = indexScript("# ONE\nINT. ROOM\nDoor opens.")
doAssert script.resolve(Anchor(id:"door",act:"ONE",heading:"INT. ROOM",excerpt:"opens")).line==3
