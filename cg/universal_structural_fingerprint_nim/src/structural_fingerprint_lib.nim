## Fingerprint what a value holds, whatever its type.
##
## `absorb` walks a type at compile time, field by field, so a field added later is covered
## without anybody remembering to. A callback or bare pointer has an address and no content
## to compare. It stops the build until its type gets an `absorb` of its own, or
## `absorbFields` leaves the field out by name.
##
## Equal contents always agree, across runs and machines. Different contents differ but for
## a 1 in 2^64 chance. Not for security, and not for values that refer back to themselves.
import std/[macros, strutils, typetraits]

type Fingerprint* = object
  lane, count: uint64

const
  primeA = 0x9E3779B185EBCA87'u64
  primeB = 0xC2B2AE3D27D4EB4F'u64
  primeC = 0x165667B19E3779F9'u64

func rotated(x: uint64, by: static int): uint64 {.inline.} =
  (x shl by) or (x shr (64 - by))

func word(f: var Fingerprint, x: uint64) {.inline.} =
  f.lane = rotated(f.lane + x * primeB, 31) * primeA
  f.count += 1

func digest*(f: Fingerprint): uint64 =
  ## The fingerprint of everything absorbed so far. More can still be absorbed.
  result = f.lane xor (f.count * primeC)
  result = (result xor (result shr 33)) * primeB
  result = (result xor (result shr 29)) * primeC
  result = result xor (result shr 32)

func `$`*(f: Fingerprint): string =
  toLowerAscii(toHex(f.digest))

func bits(x: float32): uint64 {.inline.} = uint64(cast[uint32](x))

func absorb*[T](f: var Fingerprint, x: T) =
  ## Add a value and everything in it. Give a type its own `absorb` to say it differently.
  mixin absorb
  when T is (proc):
    {.error: "A callback has no contents to fingerprint. Write an `absorb` for the type that holds it, or name the field in `absorbFields`".}
  elif T is ptr or T is pointer:
    {.error: "A pointer has no contents to fingerprint. Write an `absorb` for the type that holds it, or name the field in `absorbFields`".}
  elif T is ref:
    f.word uint64(ord(x != nil))
    if x != nil: f.absorb(x[])
  elif T is distinct:
    f.absorb(distinctBase(T)(x))
  elif T is float32:
    f.word bits(x)
  elif T is SomeFloat:
    f.word cast[uint64](float64(x))
  elif T is SomeUnsignedInt:
    f.word uint64(x)
  elif T is SomeOrdinal or T is enum or T is bool or T is char:
    f.word cast[uint64](int64(ord(x)))
  elif T is string:
    f.word uint64(x.len)
    var i = 0
    while i < x.len:
      var w = 0'u64
      for k in 0 ..< min(8, x.len - i): w = w or (uint64(ord(x[i + k])) shl (8 * k))
      f.word w
      i += 8
  elif T is set:
    f.word uint64(x.card)
    for item in x: f.absorb(item)
  elif T is array:
    when typeof(x[low(x)]) is float32:
      # Two at a time, since pictures and shapes are mostly made of these.
      const (first, count) = (ord(low(T)), x.len)
      for k in 0 ..< count div 2:
        f.word bits(x[type(low(T))(first + 2 * k)]) or (bits(x[type(low(T))(first + 2 * k + 1)]) shl 32)
      when count mod 2 == 1: f.word bits(x[high(T)])
    else:
      for item in x: f.absorb(item)
  elif T is seq:
    f.word uint64(x.len)
    for i in 0 ..< x.len: f.absorb(x[i])
  elif T is object or T is tuple:
    for item in fields(x): f.absorb(item)
  else:
    {.error: "Nothing here knows how to fingerprint " & $T.}

func fieldNames[T](): seq[string] =
  var blank: T
  for name, item in fieldPairs(blank): result.add name

func absorbFields*[T: object or tuple](f: var Fingerprint, x: T, skip: static openArray[string]) =
  ## Add every field but the ones named. A name the type does not have stops the build, so
  ## a renamed field cannot slip through.
  mixin absorb
  const left = @skip
  static:
    for name in left:
      if name notin fieldNames[T]():
        error($T & " has no `" & name & "` to leave out. It has " & fieldNames[T]().join(", "))
  for name, item in fieldPairs(x):
    when name notin left: f.absorb(item)

func fingerprint*[T](x: T): uint64 =
  ## One value, one number.
  mixin absorb
  var f: Fingerprint
  f.absorb(x)
  f.digest
