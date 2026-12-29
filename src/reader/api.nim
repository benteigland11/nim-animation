## Ticket R: Strict UTF-8 JSON Scene Reader.
## Implements SPEC §§4, 4.1, 12 and contracts/transfer.schema.json without
## lossy std/json parsing, preserving exact 1-based line and byte-column Spans
## and delegating frame-to-tick normalization to Ticket T (src/clock/api.nim).

import std/[math, strutils, tables]
import ../../contracts/v1
import ../clock/api as clockApi

const
  SupportedVersion* = 1'i64
  MaxInputBytes* = 16 * 1024 * 1024
  MaxNestingDepth* = 32
  MaxCollectionItems* = 65_536
  MaxRateComponent* = 1_000_000'i64
  MaxFrames* = 1_000_000'i64
  MaxEventDeltaFrames* = 1_000_000'i64
  PiFloat64 = 3.141592653589793'f64

type
  ShotSpans* = object
    root*: Span
    version*: Span
    id*: Span
    rate*: Span
    frames*: Span
    camera*: Span
    boxes*: seq[Span]
    events*: seq[Span]
    tracks*: seq[Span]
    bindings*: seq[Span]

  JKind = enum
    jkNull, jkBool, jkInt, jkFloat, jkString, jkArray, jkObject

  JField = object
    key: string
    keySpan: Span
    val: JNode

  JNode = ref object
    kind: JKind
    span: Span
    boolVal: bool
    intVal: int64
    floatVal: float64
    strVal: string
    elems: seq[JNode]
    fields: seq[JField]

  JsonParser = object
    text: string
    path: string
    pos: int
    line: int32
    col: int32
    depth: int
    issues: seq[Issue]

proc makeReadIssue(
    message, hint: string,
    source: Span,
    subject: Id = Id(""),
): Issue =
  Issue(
    code: "READ001",
    message: message,
    hint: hint,
    stage: "read",
    severity: Severity.error,
    subject: subject,
    source: source,
    tick: Tick(-1'i64),
  )

proc isValidId*(s: string): bool =
  ## Matches contracts/transfer.schema.json $defs/id: ^[a-z][a-z0-9_.-]{0,63}$
  if s.len == 0 or s.len > 64:
    return false
  if s[0] notin {'a'..'z'}:
    return false
  for i in 1 ..< s.len:
    if s[i] notin {'a'..'z', '0'..'9', '_', '.', '-'}:
      return false
  true

proc hasErrorIssues(issues: openArray[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc validateUtf8(text, path: string): seq[Issue] =
  ## Validates strict UTF-8 byte sequences with exact 1-based line and byte-column spans.
  var i = 0
  let n = text.len
  var line = 1'i32
  var col = 1'i32
  while i < n:
    let b0 = uint8(text[i])
    if b0 < 0x80'u8:
      if b0 == 0x0A'u8:
        inc line
        col = 1'i32
      else:
        inc col
      inc i
    elif b0 >= 0xC2'u8 and b0 <= 0xDF'u8:
      if i + 1 < n and (uint8(text[i + 1]) and 0xC0'u8) == 0x80'u8:
        i += 2
        col += 2'i32
      else:
        return @[makeReadIssue(
          "Invalid 2-byte UTF-8 sequence at byte offset " & $i & ".",
          "Encode the scene JSON file as valid UTF-8.",
          Span(path: path, line: line, column: col)
        )]
    elif b0 >= 0xE0'u8 and b0 <= 0xEF'u8:
      if i + 2 < n:
        let b1 = uint8(text[i + 1])
        let b2 = uint8(text[i + 2])
        let validB1 =
          if b0 == 0xE0'u8: (b1 >= 0xA0'u8 and b1 <= 0xBF'u8)
          elif b0 == 0xED'u8: (b1 >= 0x80'u8 and b1 <= 0x9F'u8)
          else: (b1 >= 0x80'u8 and b1 <= 0xBF'u8)
        if validB1 and (b2 and 0xC0'u8) == 0x80'u8:
          i += 3
          col += 3'i32
        else:
          return @[makeReadIssue(
            "Invalid 3-byte UTF-8 sequence at byte offset " & $i & ".",
            "Encode the scene JSON file as valid UTF-8 without overlong forms or surrogates.",
            Span(path: path, line: line, column: col)
          )]
      else:
        return @[makeReadIssue(
          "Truncated 3-byte UTF-8 sequence at end of input (byte offset " & $i & ").",
          "Ensure the scene JSON file is complete valid UTF-8.",
          Span(path: path, line: line, column: col)
        )]
    elif b0 >= 0xF0'u8 and b0 <= 0xF4'u8:
      if i + 3 < n:
        let b1 = uint8(text[i + 1])
        let b2 = uint8(text[i + 2])
        let b3 = uint8(text[i + 3])
        let validB1 =
          if b0 == 0xF0'u8: (b1 >= 0x90'u8 and b1 <= 0xBF'u8)
          elif b0 == 0xF4'u8: (b1 >= 0x80'u8 and b1 <= 0x8F'u8)
          else: (b1 >= 0x80'u8 and b1 <= 0xBF'u8)
        if validB1 and (b2 and 0xC0'u8) == 0x80'u8 and (b3 and 0xC0'u8) == 0x80'u8:
          i += 4
          col += 4'i32
        else:
          return @[makeReadIssue(
            "Invalid 4-byte UTF-8 sequence at byte offset " & $i & ".",
            "Encode the scene JSON file as valid UTF-8.",
            Span(path: path, line: line, column: col)
          )]
      else:
        return @[makeReadIssue(
          "Truncated 4-byte UTF-8 sequence at end of input (byte offset " & $i & ").",
          "Ensure the scene JSON file is complete valid UTF-8.",
          Span(path: path, line: line, column: col)
        )]
    else:
      return @[makeReadIssue(
        "Invalid UTF-8 lead byte 0x" & toHex(int(b0), 2) & " at byte offset " & $i & ".",
        "Encode the scene JSON file as valid UTF-8.",
        Span(path: path, line: line, column: col)
      )]
  @[]

proc curSpan(p: JsonParser): Span {.inline.} =
  Span(path: p.path, line: p.line, column: p.col)

proc advance(p: var JsonParser) {.inline.} =
  if p.pos < p.text.len:
    if p.text[p.pos] == '\n':
      inc p.line
      p.col = 1'i32
    else:
      inc p.col
    inc p.pos

proc skipWs(p: var JsonParser) =
  while p.pos < p.text.len:
    case p.text[p.pos]
    of ' ', '\t', '\r', '\n':
      p.advance()
    else:
      break

proc appendUtf8(dst: var string, cp: uint32) =
  if cp <= 0x7F'u32:
    dst.add(char(cp))
  elif cp <= 0x7FF'u32:
    dst.add(char(0xC0'u32 or (cp shr 6)))
    dst.add(char(0x80'u32 or (cp and 0x3F'u32)))
  elif cp <= 0xFFFF'u32:
    dst.add(char(0xE0'u32 or (cp shr 12)))
    dst.add(char(0x80'u32 or ((cp shr 6) and 0x3F'u32)))
    dst.add(char(0x80'u32 or (cp and 0x3F'u32)))
  else:
    dst.add(char(0xF0'u32 or (cp shr 18)))
    dst.add(char(0x80'u32 or ((cp shr 12) and 0x3F'u32)))
    dst.add(char(0x80'u32 or ((cp shr 6) and 0x3F'u32)))
    dst.add(char(0x80'u32 or (cp and 0x3F'u32)))

proc parseHex4(p: var JsonParser, span: Span): tuple[ok: bool, val: uint32] =
  var v = 0'u32
  for _ in 0 ..< 4:
    if p.pos >= p.text.len:
      p.issues.add(makeReadIssue(
        "Truncated \\uXXXX escape sequence in JSON string.",
        "Provide 4 hexadecimal digits after \\u.",
        span
      ))
      return (false, 0'u32)
    let ch = p.text[p.pos]
    var d: uint32
    if ch in {'0'..'9'}: d = uint32(ord(ch) - ord('0'))
    elif ch in {'a'..'f'}: d = uint32(ord(ch) - ord('a') + 10)
    elif ch in {'A'..'F'}: d = uint32(ord(ch) - ord('A') + 10)
    else:
      p.issues.add(makeReadIssue(
        "Invalid hex digit '" & $ch & "' in \\uXXXX escape sequence.",
        "Use hexadecimal digits 0-9 or a-f/A-F in \\uXXXX escapes.",
        p.curSpan()
      ))
      return (false, 0'u32)
    v = (v shl 4) or d
    p.advance()
  (true, v)

proc parseStringRaw(p: var JsonParser): tuple[ok: bool, span: Span, val: string] =
  let startSpan = p.curSpan()
  if p.pos >= p.text.len or p.text[p.pos] != '"':
    p.issues.add(makeReadIssue(
      "Expected JSON string starting with '\"'.",
      "Enclose string values and object keys in double quotes.",
      startSpan
    ))
    return (false, startSpan, "")
  p.advance() # consume opening '"'
  var buf = newStringOfCap(32)
  while p.pos < p.text.len:
    let ch = p.text[p.pos]
    if ch == '"':
      p.advance()
      return (true, startSpan, buf)
    if uint8(ch) < 0x20'u8:
      p.issues.add(makeReadIssue(
        "Unescaped control character 0x" & toHex(int(uint8(ch)), 2) & " inside JSON string.",
        "Escape control characters using \\n, \\t, or \\u00XX.",
        p.curSpan()
      ))
      return (false, startSpan, "")
    if ch == '\\':
      let escSpan = p.curSpan()
      p.advance()
      if p.pos >= p.text.len:
        p.issues.add(makeReadIssue(
          "Unterminated escape sequence in JSON string.",
          "Complete the escape sequence and close the string with '\"'.",
          escSpan
        ))
        return (false, startSpan, "")
      let esc = p.text[p.pos]
      p.advance()
      case esc
      of '"': buf.add('"')
      of '\\': buf.add('\\')
      of '/': buf.add('/')
      of 'b': buf.add('\b')
      of 'f': buf.add('\f')
      of 'n': buf.add('\n')
      of 'r': buf.add('\r')
      of 't': buf.add('\t')
      of 'u':
        let h1 = p.parseHex4(escSpan)
        if not h1.ok:
          return (false, startSpan, "")
        let cp1 = h1.val
        if cp1 >= 0xD800'u32 and cp1 <= 0xDBFF'u32:
          # High surrogate must be followed by \u + low surrogate
          if p.pos + 1 >= p.text.len or p.text[p.pos] != '\\' or p.text[p.pos + 1] != 'u':
            p.issues.add(makeReadIssue(
              "Unpaired high UTF-16 surrogate \\u" & toHex(int(cp1), 4) & " in JSON string.",
              "Pair high surrogates with a trailing low surrogate \\uDC00..\\uDFFF.",
              escSpan
            ))
            return (false, startSpan, "")
          p.advance() # '\'
          p.advance() # 'u'
          let h2 = p.parseHex4(escSpan)
          if not h2.ok:
            return (false, startSpan, "")
          let cp2 = h2.val
          if cp2 < 0xDC00'u32 or cp2 > 0xDFFF'u32:
            p.issues.add(makeReadIssue(
              "Invalid low UTF-16 surrogate \\u" & toHex(int(cp2), 4) & " following high surrogate.",
              "Follow a high surrogate with a low surrogate in range \\uDC00..\\uDFFF.",
              escSpan
            ))
            return (false, startSpan, "")
          let fullCp = 0x10000'u32 + ((cp1 - 0xD800'u32) shl 10) + (cp2 - 0xDC00'u32)
          appendUtf8(buf, fullCp)
        elif cp1 >= 0xDC00'u32 and cp1 <= 0xDFFF'u32:
          p.issues.add(makeReadIssue(
            "Unpaired low UTF-16 surrogate \\u" & toHex(int(cp1), 4) & " in JSON string.",
            "Remove the stray surrogate or encode a valid Unicode scalar value.",
            escSpan
          ))
          return (false, startSpan, "")
        else:
          appendUtf8(buf, cp1)
      else:
        p.issues.add(makeReadIssue(
          "Invalid JSON escape sequence '\\" & $esc & "'.",
          "Use only RFC 8259 escapes: \\\", \\\\, \\/, \\b, \\f, \\n, \\r, \\t, or \\uXXXX.",
          escSpan
        ))
        return (false, startSpan, "")
    else:
      buf.add(ch)
      p.advance()

  p.issues.add(makeReadIssue(
    "Unterminated JSON string literal.",
    "Add a closing double quote '\"' to terminate the string.",
    startSpan
  ))
  (false, startSpan, "")

proc parseNumber(p: var JsonParser): JNode =
  let startSpan = p.curSpan()
  let startPos = p.pos
  var isFloat = false

  if p.pos < p.text.len and p.text[p.pos] == '-':
    p.advance()

  if p.pos >= p.text.len or p.text[p.pos] notin {'0'..'9'}:
    p.issues.add(makeReadIssue(
      "Malformed JSON number at '" & p.text[startPos .. min(p.text.len - 1, startPos + 8)] & "'.",
      "Use a valid RFC 8259 numeric literal (e.g. 0, -1, 0.62).",
      startSpan
    ))
    return nil

  if p.text[p.pos] == '0':
    p.advance()
    if p.pos < p.text.len and p.text[p.pos] in {'0'..'9'}:
      p.issues.add(makeReadIssue(
        "Leading zeros are forbidden in JSON numbers.",
        "Remove leading zeros from integer or decimal literals.",
        startSpan
      ))
      return nil
  else:
    while p.pos < p.text.len and p.text[p.pos] in {'0'..'9'}:
      p.advance()

  if p.pos < p.text.len and p.text[p.pos] == '.':
    isFloat = true
    p.advance()
    if p.pos >= p.text.len or p.text[p.pos] notin {'0'..'9'}:
      p.issues.add(makeReadIssue(
        "Expected digits after decimal point in JSON number.",
        "Include at least one fractional digit after '.'.",
        startSpan
      ))
      return nil
    while p.pos < p.text.len and p.text[p.pos] in {'0'..'9'}:
      p.advance()

  if p.pos < p.text.len and p.text[p.pos] in {'e', 'E'}:
    isFloat = true
    p.advance()
    if p.pos < p.text.len and p.text[p.pos] in {'+', '-'}:
      p.advance()
    if p.pos >= p.text.len or p.text[p.pos] notin {'0'..'9'}:
      p.issues.add(makeReadIssue(
        "Expected exponent digits in JSON number.",
        "Include at least one digit after 'e'/'E'.",
        startSpan
      ))
      return nil
    while p.pos < p.text.len and p.text[p.pos] in {'0'..'9'}:
      p.advance()

  let raw = p.text[startPos ..< p.pos]
  if not isFloat:
    try:
      let iv = parseBiggestInt(raw)
      return JNode(kind: jkInt, span: startSpan, intVal: iv)
    except ValueError:
      p.issues.add(makeReadIssue(
        "Integer literal '" & raw & "' overflows 64-bit signed integer range.",
        "Provide a finite number within supported integer bounds.",
        startSpan
      ))
      return nil
  else:
    try:
      let fv = parseFloat(raw)
      if classify(fv) in {fcNan, fcInf, fcNegInf}:
        p.issues.add(makeReadIssue(
          "Floating-point literal '" & raw & "' overflows finite IEEE float64 range.",
          "Use a finite floating-point value.",
          startSpan
        ))
        return nil
      return JNode(kind: jkFloat, span: startSpan, floatVal: fv)
    except ValueError:
      p.issues.add(makeReadIssue(
        "Invalid floating-point literal '" & raw & "'.",
        "Use a valid finite JSON number.",
        startSpan
      ))
      return nil

proc parseValue(p: var JsonParser): JNode

proc parseArray(p: var JsonParser): JNode =
  let startSpan = p.curSpan()
  inc p.depth
  if p.depth > MaxNestingDepth:
    p.issues.add(makeReadIssue(
      "JSON nesting depth exceeds maximum allowed limit of " & $MaxNestingDepth & " levels.",
      "Flatten nested structures to at most " & $MaxNestingDepth & " levels.",
      startSpan
    ))
    return nil

  p.advance() # consume '['
  var elems: seq[JNode] = @[]
  p.skipWs()
  if p.pos < p.text.len and p.text[p.pos] == ']':
    p.advance()
    dec p.depth
    return JNode(kind: jkArray, span: startSpan, elems: elems)

  while true:
    p.skipWs()
    let elem = p.parseValue()
    if elem.isNil:
      dec p.depth
      return nil
    elems.add(elem)
    p.skipWs()
    if p.pos >= p.text.len:
      p.issues.add(makeReadIssue(
        "Unterminated JSON array starting at line " & $startSpan.line & ", column " & $startSpan.column & ".",
        "Close the array with ']'.",
        p.curSpan()
      ))
      dec p.depth
      return nil
    let ch = p.text[p.pos]
    if ch == ',':
      p.advance()
      p.skipWs()
      if p.pos < p.text.len and p.text[p.pos] == ']':
        p.issues.add(makeReadIssue(
          "Trailing comma before ']' is not valid JSON.",
          "Remove the trailing comma.",
          p.curSpan()
        ))
        dec p.depth
        return nil
    elif ch == ']':
      p.advance()
      dec p.depth
      return JNode(kind: jkArray, span: startSpan, elems: elems)
    else:
      p.issues.add(makeReadIssue(
        "Expected ',' or ']' in JSON array, found '" & $ch & "'.",
        "Separate array elements with ',' and close with ']'.",
        p.curSpan()
      ))
      dec p.depth
      return nil

proc parseObject(p: var JsonParser): JNode =
  let startSpan = p.curSpan()
  inc p.depth
  if p.depth > MaxNestingDepth:
    p.issues.add(makeReadIssue(
      "JSON nesting depth exceeds maximum allowed limit of " & $MaxNestingDepth & " levels.",
      "Flatten nested structures to at most " & $MaxNestingDepth & " levels.",
      startSpan
    ))
    return nil

  p.advance() # consume '{'
  var fields: seq[JField] = @[]
  var seen = initTable[string, Span]()
  p.skipWs()
  if p.pos < p.text.len and p.text[p.pos] == '}':
    p.advance()
    dec p.depth
    return JNode(kind: jkObject, span: startSpan, fields: fields)

  while true:
    p.skipWs()
    if p.pos >= p.text.len or p.text[p.pos] != '"':
      p.issues.add(makeReadIssue(
        "Expected double-quoted object key in JSON object.",
        "Quote every JSON object key with '\"' and remove any trailing comma.",
        p.curSpan()
      ))
      dec p.depth
      return nil
    let keyRes = p.parseStringRaw()
    if not keyRes.ok:
      dec p.depth
      return nil
    if seen.hasKey(keyRes.val):
      let prev = seen[keyRes.val]
      p.issues.add(makeReadIssue(
        "Duplicate JSON key '" & keyRes.val & "' (first declared at line " & $prev.line & ", column " & $prev.column & ").",
        "Remove or rename the duplicate key '" & keyRes.val & "'.",
        keyRes.span
      ))
      dec p.depth
      return nil
    seen[keyRes.val] = keyRes.span

    p.skipWs()
    if p.pos >= p.text.len or p.text[p.pos] != ':':
      p.issues.add(makeReadIssue(
        "Expected ':' after object key '" & keyRes.val & "'.",
        "Separate object keys and values with ':'.",
        p.curSpan()
      ))
      dec p.depth
      return nil
    p.advance() # consume ':'
    p.skipWs()
    let val = p.parseValue()
    if val.isNil:
      dec p.depth
      return nil
    fields.add(JField(key: keyRes.val, keySpan: keyRes.span, val: val))

    p.skipWs()
    if p.pos >= p.text.len:
      p.issues.add(makeReadIssue(
        "Unterminated JSON object starting at line " & $startSpan.line & ", column " & $startSpan.column & ".",
        "Close the object with '}'.",
        p.curSpan()
      ))
      dec p.depth
      return nil
    let ch = p.text[p.pos]
    if ch == ',':
      p.advance()
      p.skipWs()
      if p.pos < p.text.len and p.text[p.pos] == '}':
        p.issues.add(makeReadIssue(
          "Trailing comma before '}' is not valid JSON.",
          "Remove the trailing comma.",
          p.curSpan()
        ))
        dec p.depth
        return nil
    elif ch == '}':
      p.advance()
      dec p.depth
      return JNode(kind: jkObject, span: startSpan, fields: fields)
    else:
      p.issues.add(makeReadIssue(
        "Expected ',' or '}' in JSON object, found '" & $ch & "'.",
        "Separate object members with ',' and close with '}'.",
        p.curSpan()
      ))
      dec p.depth
      return nil

proc matchKeyword(p: var JsonParser, kw: string): bool =
  if p.pos + kw.len > p.text.len:
    return false
  for i in 0 ..< kw.len:
    if p.text[p.pos + i] != kw[i]:
      return false
  for _ in 0 ..< kw.len:
    p.advance()
  true

proc parseValue(p: var JsonParser): JNode =
  p.skipWs()
  if p.pos >= p.text.len:
    p.issues.add(makeReadIssue(
      "Unexpected end of JSON input while expecting a value.",
      "Provide a complete JSON document.",
      p.curSpan()
    ))
    return nil

  let sp = p.curSpan()
  let ch = p.text[p.pos]
  case ch
  of '{':
    return p.parseObject()
  of '[':
    return p.parseArray()
  of '"':
    let s = p.parseStringRaw()
    if not s.ok:
      return nil
    return JNode(kind: jkString, span: s.span, strVal: s.val)
  of '-', '0'..'9':
    return p.parseNumber()
  of 't':
    if p.matchKeyword("true"):
      return JNode(kind: jkBool, span: sp, boolVal: true)
  of 'f':
    if p.matchKeyword("false"):
      return JNode(kind: jkBool, span: sp, boolVal: false)
  of 'n':
    if p.matchKeyword("null"):
      return JNode(kind: jkNull, span: sp)
  else:
    discard

  let snippetEnd = min(p.text.len, p.pos + 12)
  let snippet = p.text[p.pos ..< snippetEnd]
  p.issues.add(makeReadIssue(
    "Unexpected token starting with '" & snippet & "' in JSON input.",
    "Use valid RFC 8259 JSON values (objects, arrays, strings, finite numbers, booleans, null).",
    sp
  ))
  nil

proc parseStrictJson(text, path: string): tuple[node: JNode, issues: seq[Issue]] =
  if text.len > MaxInputBytes:
    return (nil, @[makeReadIssue(
      "Input size " & $text.len & " bytes exceeds 16 MiB (" & $MaxInputBytes & " bytes) limit.",
      "Reduce scene JSON input size below 16 MiB.",
      Span(path: path, line: 1'i32, column: 1'i32)
    )])

  let utf8Issues = validateUtf8(text, path)
  if utf8Issues.len > 0:
    return (nil, utf8Issues)

  var parser = JsonParser(
    text: text,
    path: path,
    pos: 0,
    line: 1'i32,
    col: 1'i32,
    depth: 0,
    issues: @[]
  )
  parser.skipWs()
  if parser.pos >= parser.text.len:
    return (nil, @[makeReadIssue(
      "Empty JSON input.",
      "Provide a transfer v1 JSON object.",
      parser.curSpan()
    )])

  let root = parser.parseValue()
  if parser.issues.len > 0 or root.isNil:
    return (nil, parser.issues)

  parser.skipWs()
  if parser.pos < parser.text.len:
    parser.issues.add(makeReadIssue(
      "Unexpected trailing data after top-level JSON value.",
      "Remove extra tokens after the closing '}' of the scene object.",
      parser.curSpan()
    ))
    return (nil, parser.issues)

  (root, @[])

proc decodeFloat32(node: JNode, fieldName: string, issues: var seq[Issue]): tuple[ok: bool, val: float32] =
  var f64: float64
  case node.kind
  of jkInt:
    f64 = float64(node.intVal)
  of jkFloat:
    f64 = node.floatVal
  else:
    issues.add(makeReadIssue(
      "Field '" & fieldName & "' must be a finite number.",
      "Provide a numeric literal for '" & fieldName & "'.",
      node.span
    ))
    return (false, 0.0'f32)

  if classify(f64) in {fcNan, fcInf, fcNegInf} or abs(f64) > float64(high(float32)):
    issues.add(makeReadIssue(
      "Numeric value in field '" & fieldName & "' overflows finite IEEE float32 range.",
      "Use a finite number representable in float32.",
      node.span
    ))
    return (false, 0.0'f32)
  let f32 = float32(f64)
  if classify(f32) in {fcNan, fcInf, fcNegInf}:
    issues.add(makeReadIssue(
      "Numeric value in field '" & fieldName & "' is not finite.",
      "Use a finite float32 value.",
      node.span
    ))
    return (false, 0.0'f32)
  (true, f32)

proc decodeIntRange(
    node: JNode, fieldName: string, minVal, maxVal: int64, issues: var seq[Issue]
): tuple[ok: bool, val: int64] =
  if node.kind != jkInt:
    issues.add(makeReadIssue(
      "Field '" & fieldName & "' must be an integer in [" & $minVal & ", " & $maxVal & "].",
      "Provide an integer literal for '" & fieldName & "'.",
      node.span
    ))
    return (false, 0'i64)
  if node.intVal < minVal or node.intVal > maxVal:
    issues.add(makeReadIssue(
      "Integer value " & $node.intVal & " for '" & fieldName & "' is outside allowed range [" & $minVal & ", " & $maxVal & "].",
      "Set '" & fieldName & "' to an integer between " & $minVal & " and " & $maxVal & ".",
      node.span
    ))
    return (false, 0'i64)
  (true, node.intVal)

proc decodeVec3(node: JNode, fieldName: string, issues: var seq[Issue]): tuple[ok: bool, val: Vec3] =
  if node.kind != jkArray:
    issues.add(makeReadIssue(
      "Field '" & fieldName & "' must be a 3-element numeric array.",
      "Provide [x, y, z] for '" & fieldName & "'.",
      node.span
    ))
    return (false, [0.0'f32, 0.0'f32, 0.0'f32])
  if node.elems.len != 3:
    issues.add(makeReadIssue(
      "Field '" & fieldName & "' has " & $node.elems.len & " elements; expected exactly 3.",
      "Provide exactly 3 finite numbers [x, y, z] for '" & fieldName & "'.",
      node.span
    ))
    return (false, [0.0'f32, 0.0'f32, 0.0'f32])
  var v: Vec3
  var ok = true
  for i in 0 .. 2:
    let comp = decodeFloat32(node.elems[i], fieldName & "[" & $i & "]", issues)
    if not comp.ok:
      ok = false
    else:
      v[i] = comp.val
  (ok, v)

proc decodeId(node: JNode, fieldName: string, allowEmpty: bool, issues: var seq[Issue]): tuple[ok: bool, val: Id] =
  if node.kind != jkString:
    issues.add(makeReadIssue(
      "Field '" & fieldName & "' must be an identifier string.",
      "Provide a string matching ^[a-z][a-z0-9_.-]{0,63}$ for '" & fieldName & "'.",
      node.span
    ))
    return (false, Id(""))
  if allowEmpty and node.strVal.len == 0:
    return (true, Id(""))
  if not isValidId(node.strVal):
    issues.add(makeReadIssue(
      "Invalid identifier '" & node.strVal & "' in field '" & fieldName & "' (must match ^[a-z][a-z0-9_.-]{0,63}$).",
      "Use 1-64 lowercase ASCII letters, digits, '_', '.', or '-', starting with a-z.",
      node.span
    ))
    return (false, Id(""))
  (true, Id(node.strVal))

proc checkObjectKeys(
    node: JNode,
    objName: string,
    requiredKeys: openArray[string],
    issues: var seq[Issue],
): Table[string, JField] =
  result = initTable[string, JField](requiredKeys.len * 2 + 1)
  for f in node.fields:
    var allowed = false
    for rk in requiredKeys:
      if f.key == rk:
        allowed = true
        break
    if not allowed:
      issues.add(makeReadIssue(
        "Unknown field '" & f.key & "' in " & objName & ".",
        "Remove unknown field '" & f.key & "'; allowed keys are: " & requiredKeys.join(", ") & ".",
        f.keySpan
      ))
    else:
      result[f.key] = f

  for rk in requiredKeys:
    if not result.hasKey(rk):
      issues.add(makeReadIssue(
        "Missing required field '" & rk & "' in " & objName & ".",
        "Add required field '" & rk & "' to " & objName & ".",
        node.span
      ))

proc decodeCamera(node: JNode, issues: var seq[Issue]): tuple[ok: bool, val: Camera] =
  if node.kind != jkObject:
    issues.add(makeReadIssue(
      "Field 'camera' must be a JSON object.",
      "Provide camera object with eye, target, up, vfovRad, nearM, and farM.",
      node.span
    ))
    return (false, Camera())

  let before = issues.len
  let fields = checkObjectKeys(node, "camera", ["eye", "target", "up", "vfovRad", "nearM", "farM"], issues)
  if issues.len > before:
    return (false, Camera())

  let eye = decodeVec3(fields["eye"].val, "camera.eye", issues)
  let target = decodeVec3(fields["target"].val, "camera.target", issues)
  let up = decodeVec3(fields["up"].val, "camera.up", issues)
  let vfov = decodeFloat32(fields["vfovRad"].val, "camera.vfovRad", issues)
  let nearM = decodeFloat32(fields["nearM"].val, "camera.nearM", issues)
  let farM = decodeFloat32(fields["farM"].val, "camera.farM", issues)

  if vfov.ok:
    let vf64 =
      if fields["vfovRad"].val.kind == jkFloat: fields["vfovRad"].val.floatVal
      else: float64(fields["vfovRad"].val.intVal)
    if vf64 <= 0.0 or vf64 >= PiFloat64 or float64(vfov.val) <= 0.0 or float64(vfov.val) >= PiFloat64:
      issues.add(makeReadIssue(
        "Field 'camera.vfovRad' value " & $vf64 & " is outside exclusive interval (0, pi).",
        "Set camera.vfovRad strictly between 0 and 3.141592653589793 radians.",
        fields["vfovRad"].val.span
      ))
  if nearM.ok and nearM.val <= 0.0'f32:
    issues.add(makeReadIssue(
      "Field 'camera.nearM' must be strictly positive (> 0).",
      "Set camera.nearM to a positive distance in metres.",
      fields["nearM"].val.span
    ))
  if farM.ok and farM.val <= 0.0'f32:
    issues.add(makeReadIssue(
      "Field 'camera.farM' must be strictly positive (> 0).",
      "Set camera.farM to a positive distance in metres.",
      fields["farM"].val.span
    ))

  if issues.len > before or not (eye.ok and target.ok and up.ok and vfov.ok and nearM.ok and farM.ok):
    return (false, Camera())

  (true, Camera(
    eye: Point[World](eye.val),
    target: Point[World](target.val),
    up: Direction[World](up.val),
    vfovRad: vfov.val,
    nearM: nearM.val,
    farM: farM.val
  ))

proc decodeBoxes(node: JNode, issues: var seq[Issue]): tuple[boxes: seq[Box], spans: seq[Span]] =
  if node.kind != jkArray:
    issues.add(makeReadIssue(
      "Field 'boxes' must be a JSON array.",
      "Provide an array of box objects for 'boxes'.",
      node.span
    ))
    return
  if node.elems.len > MaxCollectionItems:
    issues.add(makeReadIssue(
      "Field 'boxes' contains " & $node.elems.len & " items, exceeding limit of " & $MaxCollectionItems & ".",
      "Keep 'boxes' length at most " & $MaxCollectionItems & ".",
      node.span
    ))
    return

  result.boxes = newSeqOfCap[Box](node.elems.len)
  result.spans = newSeqOfCap[Span](node.elems.len)
  for idx, elem in node.elems:
    let ctx = "boxes[" & $idx & "]"
    if elem.kind != jkObject:
      issues.add(makeReadIssue(
        "Entry " & ctx & " must be a JSON object.",
        "Each box must be an object with id, home, extent, and albedo.",
        elem.span
      ))
      continue
    let before = issues.len
    let fields = checkObjectKeys(elem, ctx, ["id", "home", "extent", "albedo"], issues)
    if issues.len > before:
      continue
    let idRes = decodeId(fields["id"].val, ctx & ".id", allowEmpty = false, issues)
    let homeRes = decodeVec3(fields["home"].val, ctx & ".home", issues)
    let extRes = decodeVec3(fields["extent"].val, ctx & ".extent", issues)
    let albRes = decodeVec3(fields["albedo"].val, ctx & ".albedo", issues)

    if extRes.ok:
      for c in 0 .. 2:
        if extRes.val[c] <= 0.0'f32:
          issues.add(makeReadIssue(
            "Field '" & ctx & ".extent[" & $c & "]' value " & $extRes.val[c] & " must be strictly positive (> 0).",
            "Set all box extent components to positive lengths in metres.",
            fields["extent"].val.elems[c].span
          ))
    if albRes.ok:
      for c in 0 .. 2:
        if albRes.val[c] < 0.0'f32 or albRes.val[c] > 1.0'f32:
          issues.add(makeReadIssue(
            "Field '" & ctx & ".albedo[" & $c & "]' value " & $albRes.val[c] & " must be within [0, 1].",
            "Set all linear albedo components within [0, 1].",
            fields["albedo"].val.elems[c].span
          ))
    if issues.len == before:
      result.boxes.add(Box(
        id: idRes.val,
        home: Point[World](homeRes.val),
        extent: extRes.val,
        albedo: albRes.val
      ))
      result.spans.add(fields["id"].val.span)

proc decodeFrameEvents(node: JNode, issues: var seq[Issue]): seq[clockApi.FrameEvent] =
  if node.kind != jkArray:
    issues.add(makeReadIssue(
      "Field 'events' must be a JSON array.",
      "Provide an array of [id, after, deltaFrames] tuples for 'events'.",
      node.span
    ))
    return @[]
  if node.elems.len > MaxCollectionItems:
    issues.add(makeReadIssue(
      "Field 'events' contains " & $node.elems.len & " items, exceeding limit of " & $MaxCollectionItems & ".",
      "Keep 'events' length at most " & $MaxCollectionItems & ".",
      node.span
    ))
    return @[]

  result = newSeqOfCap[clockApi.FrameEvent](node.elems.len)
  for idx, elem in node.elems:
    let ctx = "events[" & $idx & "]"
    if elem.kind != jkArray or elem.elems.len != 3:
      issues.add(makeReadIssue(
        "Entry " & ctx & " must be a 3-element array [id, after, deltaFrames].",
        "Format each event as [\"id\", \"predecessor_or_empty\", deltaFrames].",
        elem.span
      ))
      continue
    let before = issues.len
    let idRes = decodeId(elem.elems[0], ctx & "[0]", allowEmpty = false, issues)
    let afterRes = decodeId(elem.elems[1], ctx & "[1]", allowEmpty = true, issues)
    let deltaRes = decodeIntRange(elem.elems[2], ctx & "[2]", 0'i64, MaxEventDeltaFrames, issues)
    if issues.len == before and idRes.ok and afterRes.ok and deltaRes.ok:
      # Anchor event Span on the ID token (elem.elems[0].span), matching contracts/issue.json
      # where transfer.json line 11 ["lift","locked",2] has column 6.
      result.add(clockApi.FrameEvent(
        id: idRes.val,
        after: afterRes.val,
        frames: deltaRes.val,
        source: elem.elems[0].span
      ))

proc decodeTracks(node: JNode, issues: var seq[Issue]): tuple[tracks: seq[Segment], spans: seq[Span]] =
  if node.kind != jkArray:
    issues.add(makeReadIssue(
      "Field 'tracks' must be a JSON array.",
      "Provide an array of [target, first, last, startPos, endPos] tuples for 'tracks'.",
      node.span
    ))
    return
  if node.elems.len > MaxCollectionItems:
    issues.add(makeReadIssue(
      "Field 'tracks' contains " & $node.elems.len & " items, exceeding limit of " & $MaxCollectionItems & ".",
      "Keep 'tracks' length at most " & $MaxCollectionItems & ".",
      node.span
    ))
    return

  result.tracks = newSeqOfCap[Segment](node.elems.len)
  result.spans = newSeqOfCap[Span](node.elems.len)
  for idx, elem in node.elems:
    let ctx = "tracks[" & $idx & "]"
    if elem.kind != jkArray or elem.elems.len != 5:
      issues.add(makeReadIssue(
        "Entry " & ctx & " must be a 5-element array [target, first, last, a, b].",
        "Format each track segment as [targetId, firstEvent, lastEvent, [ax,ay,az], [bx,by,bz]].",
        elem.span
      ))
      continue
    let before = issues.len
    let targetRes = decodeId(elem.elems[0], ctx & "[0]", allowEmpty = false, issues)
    let firstRes = decodeId(elem.elems[1], ctx & "[1]", allowEmpty = false, issues)
    let lastRes = decodeId(elem.elems[2], ctx & "[2]", allowEmpty = false, issues)
    let aRes = decodeVec3(elem.elems[3], ctx & "[3]", issues)
    let bRes = decodeVec3(elem.elems[4], ctx & "[4]", issues)
    if issues.len == before and targetRes.ok and firstRes.ok and lastRes.ok and aRes.ok and bRes.ok:
      result.tracks.add(Segment(
        target: targetRes.val,
        first: firstRes.val,
        last: lastRes.val,
        a: Point[World](aRes.val),
        b: Point[World](bRes.val)
      ))
      result.spans.add(elem.elems[0].span)

proc decodeBindings(node: JNode, issues: var seq[Issue]): tuple[bindings: seq[Attachment], spans: seq[Span]] =
  if node.kind != jkArray:
    issues.add(makeReadIssue(
      "Field 'bindings' must be a JSON array.",
      "Provide an array of [parent, child, first, last, offset] tuples for 'bindings'.",
      node.span
    ))
    return
  if node.elems.len > MaxCollectionItems:
    issues.add(makeReadIssue(
      "Field 'bindings' contains " & $node.elems.len & " items, exceeding limit of " & $MaxCollectionItems & ".",
      "Keep 'bindings' length at most " & $MaxCollectionItems & ".",
      node.span
    ))
    return

  result.bindings = newSeqOfCap[Attachment](node.elems.len)
  result.spans = newSeqOfCap[Span](node.elems.len)
  for idx, elem in node.elems:
    let ctx = "bindings[" & $idx & "]"
    if elem.kind != jkArray or elem.elems.len != 5:
      issues.add(makeReadIssue(
        "Entry " & ctx & " must be a 5-element array [parent, child, first, last, offset].",
        "Format each binding as [parentId, childId, firstEvent, lastEvent, [ox,oy,oz]].",
        elem.span
      ))
      continue
    let before = issues.len
    let parentRes = decodeId(elem.elems[0], ctx & "[0]", allowEmpty = false, issues)
    let childRes = decodeId(elem.elems[1], ctx & "[1]", allowEmpty = false, issues)
    let firstRes = decodeId(elem.elems[2], ctx & "[2]", allowEmpty = false, issues)
    let lastRes = decodeId(elem.elems[3], ctx & "[3]", allowEmpty = false, issues)
    let offRes = decodeVec3(elem.elems[4], ctx & "[4]", issues)
    if issues.len == before and parentRes.ok and childRes.ok and firstRes.ok and lastRes.ok and offRes.ok:
      result.bindings.add(Attachment(
        parent: parentRes.val,
        child: childRes.val,
        first: firstRes.val,
        last: lastRes.val,
        offset: Direction[Local](offRes.val)
      ))
      result.spans.add(elem.elems[0].span)

proc attachSpanIfEmpty(issues: seq[Issue], fallbackSpan: Span): seq[Issue] =
  result = newSeqOfCap[Issue](issues.len)
  for iss in issues:
    var copyIss = iss
    if copyIss.source.path.len == 0 and copyIss.source.line == 0 and copyIss.source.column == 0:
      copyIss.source = fallbackSpan
    result.add(copyIss)

proc readShotWithSpans*(text, path: string): Report[tuple[shot: Shot, spans: ShotSpans]] =
  ## Strictly parses UTF-8 transfer v1 JSON, validates schema constraints with READ001,
  ## normalizes rate and events via Ticket T (clockApi), and preserves exact source Spans
  ## for downstream Planner/Driver diagnostics (including unresolved entity references).
  let parsed = parseStrictJson(text, path)
  if parsed.issues.len > 0 or parsed.node.isNil:
    return Report[tuple[shot: Shot, spans: ShotSpans]](issues: parsed.issues)

  let root = parsed.node
  if root.kind != jkObject:
    return Report[tuple[shot: Shot, spans: ShotSpans]](
      issues: @[makeReadIssue(
        "Top-level JSON value must be a transfer v1 object.",
        "Wrap the scene fields inside a top-level JSON object {...}.",
        root.span
      )]
    )

  var issues: seq[Issue] = @[]
  let fields = checkObjectKeys(
    root, "root",
    ["version", "id", "rate", "frames", "camera", "boxes", "events", "tracks", "bindings"],
    issues
  )
  if issues.len > 0:
    return Report[tuple[shot: Shot, spans: ShotSpans]](issues: issues)

  var spans = ShotSpans(
    root: root.span,
    version: fields["version"].val.span,
    id: fields["id"].val.span,
    rate: fields["rate"].val.span,
    frames: fields["frames"].val.span,
    camera: fields["camera"].val.span
  )

  # version == 1
  if fields["version"].val.kind != jkInt or fields["version"].val.intVal != SupportedVersion:
    let gotStr =
      if fields["version"].val.kind == jkInt: $fields["version"].val.intVal
      else: $fields["version"].val.kind
    issues.add(makeReadIssue(
      "Unsupported scene format version (" & gotStr & "); only version 1 is supported.",
      "Set \"version\": 1.",
      fields["version"].val.span
    ))

  # id
  let idRes = decodeId(fields["id"].val, "id", allowEmpty = false, issues)

  # rate: [num, den] in 1..1_000_000
  var rawRate = Rate(num: 0'i32, den: 0'i32)
  let rateNode = fields["rate"].val
  if rateNode.kind != jkArray or rateNode.elems.len != 2:
    issues.add(makeReadIssue(
      "Field 'rate' must be a 2-element integer array [numerator, denominator].",
      "Provide a rational rate such as [30, 1] or [30000, 1001].",
      rateNode.span
    ))
  else:
    let numRes = decodeIntRange(rateNode.elems[0], "rate[0]", 1'i64, MaxRateComponent, issues)
    let denRes = decodeIntRange(rateNode.elems[1], "rate[1]", 1'i64, MaxRateComponent, issues)
    if numRes.ok and denRes.ok:
      rawRate = Rate(num: int32(numRes.val), den: int32(denRes.val))

  # frames: integer in 1..1_000_000
  let framesRes = decodeIntRange(fields["frames"].val, "frames", 1'i64, MaxFrames, issues)

  # camera
  let camRes = decodeCamera(fields["camera"].val, issues)

  # boxes, events, tracks, bindings
  let boxesRes = decodeBoxes(fields["boxes"].val, issues)
  let frameEvents = decodeFrameEvents(fields["events"].val, issues)
  let tracksRes = decodeTracks(fields["tracks"].val, issues)
  let bindingsRes = decodeBindings(fields["bindings"].val, issues)

  if issues.len > 0:
    return Report[tuple[shot: Shot, spans: ShotSpans]](issues: issues)

  # Schema & syntax passed cleanly; now reduce rate and normalize events via Ticket T.
  let rateRep = clockApi.reduceRate(rawRate)
  if hasErrorIssues(rateRep.issues):
    return Report[tuple[shot: Shot, spans: ShotSpans]](
      issues: attachSpanIfEmpty(rateRep.issues, spans.rate)
    )
  let reducedRate = rateRep.value

  let framesVal = int32(framesRes.val)
  let normRep = clockApi.normalize(frameEvents, reducedRate, framesVal)
  if hasErrorIssues(normRep.issues):
    return Report[tuple[shot: Shot, spans: ShotSpans]](
      issues: attachSpanIfEmpty(normRep.issues, spans.frames)
    )

  spans.boxes = boxesRes.spans
  spans.tracks = tracksRes.spans
  spans.bindings = bindingsRes.spans
  spans.events = newSeqOfCap[Span](normRep.value.len)
  for ev in normRep.value:
    spans.events.add(ev.source)

  let shot = Shot(
    id: idRes.val,
    rate: reducedRate,
    frames: framesVal,
    camera: camRes.val,
    boxes: boxesRes.boxes,
    events: normRep.value,
    tracks: tracksRes.tracks,
    bindings: bindingsRes.bindings
  )
  Report[tuple[shot: Shot, spans: ShotSpans]](
    value: (shot: shot, spans: spans),
    issues: @[]
  )

proc readShot*(text, path: string): Report[Shot] =
  ## Matches contracts/ports.ReadShot.
  let rep = readShotWithSpans(text, path)
  if hasErrorIssues(rep.issues):
    return Report[Shot](issues: rep.issues)
  Report[Shot](value: rep.value.shot, issues: rep.issues)
