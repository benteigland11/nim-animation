## Development GPU counterpart of zelligeTileWall. On room-sized flat
## panels a vertex bake cannot resolve even the spacing between tiles.
import ./[surface, interior, api]

func interiorBindings*(): seq[typeof(Finish().shader)] =
  @[zelligeTileWall().shader]

const interiorGlsl* = emitProceduralMaterialGlsl(1, """
    float wobble = valueNoise3(worldP*34.0,251u)*0.0014;
    vec2 grid = (vec2(worldP.x+worldP.z, worldP.y)+wobble*vec2(1.0,0.8))/vec2(0.145,0.068);
    grid.x += 0.5*mod(floor(grid.y),2.0);
    vec2 id = floor(grid), uv = fract(grid);
    vec2 edge = min(uv,1.0-uv);
    vec2 mask = smoothstep(vec2(0.018,0.032),vec2(0.044,0.074),edge);
    float glaze = mask.x*mask.y;
    // Pin contraction order. A one-ulp change before the hash can recolor
    // an entire tile when switching between GL and SPIR-V.
    precise float h1 = fract(sin(fma(id.x,127.1,id.y*311.7))*43758.5453);
    precise float h2 = fract(sin(fma(id.x,269.5,id.y*183.3))*28461.1234);
    precise float h3 = fract(sin(fma(id.x,419.2,id.y*97.1))*19384.5123);
    vec3 tile = mix(vec3(0.007,0.035,0.034),vec3(0.017,0.076,0.060),h1);
    tile = mix(tile,vec3(0.034,0.098,0.068),h2*0.44);
    tile *= 1.18-0.25*smoothstep(0.07,0.34,min(edge.x,edge.y*0.6));
    vec3 mortar = vec3(0.105,0.102,0.096)*(0.96+0.18*valueNoise3(worldP*260.0,389u));
    albedo = mix(mortar,tile,glaze);
    roughness = mix(0.90,0.11+0.08*h3,glaze);
    coat = 0.90*glaze;
    coatRough = 0.065+0.065*h2;
    vec2 slope = 0.00105*PI*vec2(cos(PI*uv.x)*sin(PI*uv.y),sin(PI*uv.x)*cos(PI*uv.y));
    slope = (slope + (vec2(h2,h3)-0.5)*vec2(0.0054,0.0036))/vec2(0.145,0.068);
    vec3 gradient = vec3(slope.x,slope.y,slope.x);
    N -= glaze*(gradient-N*dot(N,gradient));
""")
