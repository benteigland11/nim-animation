import optical_lens_lib

let dg = doubleGauss50mm(fNumber = 2.0'f32, blades = 7)
let ct = cookeTriplet40mm(fNumber = 2.8'f32, blades = 6)
let an = anamorphic50mm(fNumber = 2.4'f32, blades = 7)
echo dg.name, " EFL=", dg.focalLengthMm, " mm, len=", dg.totalLengthMm, " mm, zSens(2m)=", sensorZForFocus(dg, 2000.0'f32)
echo ct.name, " EFL=", ct.focalLengthMm, " mm, len=", ct.totalLengthMm, " mm, zSens(2m)=", sensorZForFocus(ct, 2000.0'f32)
echo an.name, " EFL=", an.focalLengthMm, " mm"
