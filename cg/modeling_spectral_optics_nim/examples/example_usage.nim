import spectral_optics_lib

let waves = sampleHeroWavelengths(4, 0.25'f32)
let warmSpec = blackbodyHero(waves, kelvin(4200.0'f32))
let whiteSpec = blackbodyHero(waves, kelvin(5778.0'f32))
let warmRgb = heroToLinearSrgb(waves, warmSpec)
let whiteRgb = heroToLinearSrgb(waves, whiteSpec)
let agxWarm = agxTonemap([warmRgb[0] * 10.0'f32, warmRgb[1] * 10.0'f32, warmRgb[2] * 10.0'f32])
let crownBlue = cauchyIor(1.52'f32, 58.0'f32, nm(450.0'f32))
let crownRed = cauchyIor(1.52'f32, 58.0'f32, nm(650.0'f32))
echo "4200K linear sRGB: ", warmRgb
echo "5778K linear sRGB: ", whiteRgb
echo "AgX 10x warm: ", agxWarm
echo "Crown glass dispersion n(450nm)=", crownBlue, " n(650nm)=", crownRed
