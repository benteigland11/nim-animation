## Optional Cairo A8 masks. Typeset once before launching the renderer.
## Fixed storage allows allocation-free sampling from every shader thread.
import std/math
when defined(macosx):
  from ./maclibs import macLibrary
  template cairo:string=macLibrary("libcairo.2.dylib")  # Asked for as the program loads, before any variable is set.
else:
  const cairo="libcairo.so.2"
{.push dynlib:cairo, cdecl, importc.}
proc cairo_image_surface_create_for_data(p:pointer,format,w,h,stride:cint):pointer
proc cairo_create(s:pointer):pointer
proc cairo_select_font_face(cr:pointer,family:cstring,slant,weight:cint)
proc cairo_set_font_size(cr:pointer,size:cdouble)
proc cairo_text_extents(cr:pointer,text:cstring,ext:ptr array[6,cdouble])
proc cairo_move_to(cr:pointer,x,y:cdouble)
proc cairo_show_text(cr:pointer,text:cstring)
proc cairo_status(cr:pointer):cint
proc cairo_destroy(cr:pointer)
proc cairo_surface_flush(s:pointer)
proc cairo_surface_destroy(s:pointer)
{.pop.}

type
  Plate*[Width,Height:static int] = object
    pixels:array[Width*Height,uint8]
  Line* = object
    text*, family*:string
    centre*, baseline*, size*:float32  ## pixel coordinates
    italic*, bold*:bool

proc typeset*[W,H](plate:var Plate[W,H],lines:openArray[Line]) =
  static: doAssert W mod 4 == 0 and W > 0 and H > 0
  zeroMem(addr plate.pixels[0],W*H)
  let surface = cairo_image_surface_create_for_data(addr plate.pixels[0],2,W,H,W)
  defer: cairo_surface_destroy(surface)
  let cr = cairo_create(surface)
  defer: cairo_destroy(cr)
  for line in lines:
    if not (line.size > 0 and line.size <= H.float32):
      raise newException(ValueError,"Type size outside plate")
    cairo_select_font_face(cr,line.family.cstring,cint(line.italic),cint(line.bold))
    cairo_set_font_size(cr,line.size)
    var box:array[6,cdouble]
    cairo_text_extents(cr,line.text.cstring,addr box)
    cairo_move_to(cr,line.centre-box[0]-box[2]*0.5,line.baseline)
    cairo_show_text(cr,line.text.cstring)
  cairo_surface_flush(surface)
  if cairo_status(cr)!=0: raise newException(ValueError,"Could not set type")

func coverage*[W,H](plate: Plate[W,H],x,y:float32):float32 {.inline.} =
  if not (x>=0 and y>=0 and x<(W-1).float32 and y<(H-1).float32): return 0
  let i = x.int + W*y.int
  let u = x-floor(x)
  let v = y-floor(y)
  template row(k:int):float32 =
    (plate.pixels[k].float32*(1-u)+plate.pixels[k+1].float32*u)
  (row(i)*(1-v)+row(i+W)*v)*(1'f32/255)
