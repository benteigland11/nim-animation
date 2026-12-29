import clip_frame_index_lib
let idx = buildIndex([spec("insert","camera",frames(20),frame(7))])
doAssert int(idx.locate(FilmFrame(3)).local) == 10
