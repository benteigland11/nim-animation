## Geometry-only reviews at the same shutter times as the two release takes.
import sculpt/contacts
import ./essay, ./records

proc penContacts*(): seq[ContactResult] =
  # The first and last writing frames include some approach and departure.
  # Check the stricter seated-tip tolerance throughout the inner stroke.
  auditContacts(macroLens, [
    clears("/pen/iridium","/essay",0,17,metres(0.00005)),
    touches("/pen/iridium","/essay",17,61,metres(0.00005)),
    touches("/pen/iridium","/essay",18,60,metres(0.00001)),
    clears("/pen/iridium","/essay",61,96,metres(0.00005))], take(slices=4))

proc drawerContacts*(): seq[ContactResult] =
  auditContacts(records.records, [
    touches("/driverHand/flesh","/screwdriver/grip",0,156,metres(0.0001)),
    touches("/screwdriver/tip","/file17/bolt0/head",0,101,metres(0.0001)),
    clears("/screwdriver/tip","/file17/bolt0/head",104,156,metres(0.005)),
    touches("/steadyHand/flesh","/file17/handle",129,147,metres(0.001)),
    clears("/steadyHand/flesh","/file17/handle",153,156,metres(0.01))],
    proc(frame:int): Take = recordsTake(frame))

when isMainModule:
  import std/json
  var ok = true
  for report in penContacts() & drawerContacts():
    echo $report.toJson
    if not report.passed: ok = false
  if not ok: quit(1)
