## Water pools in world space. Grease, scratches and chips stay in part space.
import sculpt/[api,surface]
proc dockFinish(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  let x=p.position.rawVec3
  let wet=smoothstep(-0.3,0.2,valueNoise3(x*1.5,172))
  r.roughness=0.56-0.415*wet
  r.coat=wet*0.82
  r.dye=r.dye*(1-0.6*wet)
proc patina(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  let n=valueNoise3(p.local.rawVec3*14,12)
  r.dye=r.dye*(0.84+0.24*n)
  r.roughness=clamp(r.roughness+0.08*n,0.06,0.94)
func used*(m:Finish):Finish=m.coated(shader=patina)
func wet*(m:Finish):Finish=m.coated(shader=dockFinish)
func dockBindings*():seq[typeof(Finish().shader)]= @[dockFinish,patina]
const dockGlsl* = """
void evalProceduralMaterial(uint shaderId, vec3 worldP, vec3 localP, inout vec3 albedo,
                            inout float roughness, inout float metal, inout float coat,
                            inout float coatRough, inout vec3 N) {
  if (shaderId == 1u) {
    vec3 p = worldP * vec3(1.28,1.,0.78);
    float grain = valueNoise3(p*83.,118u);
    float wet = smoothstep(-0.24,0.15,valueNoise3(p*1.32,172u)+0.44*valueNoise3(p*5.9,42u)+0.17*grain);
    float ripples = valueNoise3(p*vec3(10.,1.,31.),12u);
    roughness = mix(.63,.19,wet) + .1*grain;
    albedo *= (0.71-0.45*wet)*(1.+0.38*grain);
    coat = .82*wet;
    coatRough = 0.094+0.055*ripples;
    N = normalize(N+vec3(grain,0.,ripples)*mix(.103,.019,wet));
  } else if (shaderId == 2u) {
    vec3 p=localP;
    vec3 border=abs(vec3(.5)-abs(p));
    float edge = 1.-smoothstep(0.006,0.038,min(max(border.x,border.y),
      min(max(border.y,border.z),max(border.x,border.z))));
    float fleck=valueNoise3(p*97.,179u);
    float dirt=valueNoise3(p*6.7,81u)+.45*valueNoise3(p*24.,21u);
    float scrape=smoothstep(.68,.85,valueNoise3(p*vec3(9.,176.,35.),107u)+.27*fleck);
    float wear=clamp(edge*smoothstep(-.32,.61,fleck+.49*dirt)+.22*scrape,0.,1.);
    albedo=mix(albedo*(.83+.24*dirt+.089*fleck),vec3(.355,.316,.26),wear*.74);
    roughness=clamp(roughness+.064+.11*dirt+.065*fleck-.145*wear,.082,.9);
    metal=mix(metal,.87,wear);
    coat*=1.-wear;
  }
}
"""
