## Any plain value as bytes and back: numbers, text, sequences and objects of them. For a
## copy this same program reads, beside a file or down a pipe. It is no file format.
import std/typetraits

proc pack*[T](into: var string, x: T) =
  when T is string:
    into.pack x.len
    into.add x
  elif T is seq:
    into.pack x.len
    when supportsCopyMem(typeof(x[0])):
      if x.len > 0:
        let at = into.len
        into.setLen at + x.len * sizeof(x[0])
        copyMem(addr into[at], unsafeAddr x[0], x.len * sizeof(x[0]))
    else:
      for q in x: into.pack q
  elif (T is ref) or (T is ptr) or (T is pointer) or (T is proc): {.error: "Only plain values can be packed, not " & $T.}
  elif supportsCopyMem(T):
    let at = into.len
    into.setLen at + sizeof(T)
    copyMem(addr into[at], unsafeAddr x, sizeof(T))
  elif T is object or T is tuple:
    for q in x.fields: into.pack q
  else: {.error: "Only plain values can be packed, not " & $T.}

proc unpack*[T](text: string, at: var int, x: var T) =
  ## Raises `ValueError` where the bytes end too soon.
  template need(n: int) =
    if n < 0 or n > text.len - at: raise newException(ValueError, "The packed copy is cut short")
  when T is string:
    var n: int
    text.unpack(at, n)
    need n
    x = text[at ..< at + n]
    at += n
  elif T is seq:
    var n: int
    text.unpack(at, n)
    need n  # Every element takes at least a byte.
    when supportsCopyMem(typeof(x[0])):
      if n > (text.len - at) div sizeof(x[0]): raise newException(ValueError, "The packed copy is cut short")
      x.setLen n
      if n > 0: copyMem(addr x[0], unsafeAddr text[at], n * sizeof(x[0]))
      at += n * sizeof(x[0])
    else:
      x.setLen n
      for q in x.mitems: text.unpack(at, q)
  elif supportsCopyMem(T):
    need sizeof(T)
    copyMem(addr x, unsafeAddr text[at], sizeof(T))
    at += sizeof(T)
  else:
    for q in x.fields: text.unpack(at, q)

proc layout*(T: typedesc): string =
  ## What packed bytes of a type mean. It changes when the type does.
  when T is string: "s"
  elif T is seq: "[" & layout(typeof(default(T)[0])) & "]"
  elif T is object or T is tuple:
    result = "(" & $sizeof(T)
    for name, q in default(T).fieldPairs: result.add " " & name & ":" & layout(typeof(q))
    result.add ")"
  else: $T & $sizeof(T)
