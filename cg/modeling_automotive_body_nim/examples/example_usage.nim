import automotive_body_lib

proc main() =
  let stations = [
    BodySection(z: -2.10'f32, yBottom: 0.17'f32, yTop: 0.78'f32, halfWidth: 0.94'f32,
                crownY: 0.07'f32, tumblehome: 0.14'f32, lowerPinch: 0.12'f32,
                cornerRound: 0.55'f32, halfSide: 0),
    BodySection(z: -0.20'f32, yBottom: 0.14'f32, yTop: 1.04'f32, halfWidth: 0.97'f32,
                crownY: 0.09'f32, tumblehome: 0.25'f32, lowerPinch: 0.10'f32,
                cornerRound: 0.65'f32, halfSide: 0),
    BodySection(z: 2.15'f32, yBottom: 0.13'f32, yTop: 0.46'f32, halfWidth: 0.88'f32,
                crownY: 0.04'f32, tumblehome: 0.16'f32, lowerPinch: 0.20'f32,
                cornerRound: 0.62'f32, halfSide: 0),
  ]
  let body = buildCurvedShell(stations)
  let fender = buildWheelArchFender([0.82'f32, 0.34'f32, 1.35'f32])
  let tire = buildTireMesh()
  let rim = buildSpokeRimMesh()
  let brakes = buildBrakeAssembly()
  let diffuser = buildDiffuserMesh()

  echo "Automotive body triangles: ", body.triangles.len
  echo "Wheel-arch fender triangles: ", fender.triangles.len
  echo "Tire triangles: ", tire.triangles.len
  echo "Forged spoke rim triangles: ", rim.triangles.len
  echo "Brake rotor/caliper triangles: ", brakes.rotor.triangles.len, " / ", brakes.caliper.triangles.len
  echo "Rear diffuser triangles: ", diffuser.triangles.len

main()
