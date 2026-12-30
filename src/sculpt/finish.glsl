// Pixel centres, linear RGB and axial metre depths match temporal.nim.
// Parameters and the normalized glow kernel are emitted by Nim.
layout(local_size_x=8, local_size_y=8) in;
layout(location=0) uniform ivec2 stepBand;
struct Pose { vec4 x,y,z; uvec4 previous; };
struct History { vec4 rgbAge, dyeZ, nId; };
layout(std430,binding=1) readonly buffer Motion { Pose poses[]; };
layout(std430,binding=2) readonly buffer Past { History past[]; };
layout(std430,binding=3) buffer Future { History nextFrame[]; };
layout(std430,binding=4) buffer Output { vec4 outputPixels[]; };
layout(std430,binding=5) readonly buffer Denoised { vec4 clean[]; };
layout(std430,binding=6) readonly buffer Dye { vec4 dye[]; };
layout(std430,binding=7) readonly buffer Normals { vec4 normals[]; };
layout(std430,binding=8) readonly buffer Depth { float depths[]; };
layout(std430,binding=9) readonly buffer Labels { uint ids[]; };
layout(std430,binding=10) buffer Light { vec4 light[]; };
layout(std430,binding=11) buffer Blur { vec4 tmp[]; };
layout(std430,binding=12) writeonly buffer ReducedDepth { float reducedZ[]; };
layout(std430,binding=13) writeonly buffer ReducedLabels { uint reducedIds[]; };

vec3 rgb(int i) {return max(clean[i].xyz,vec3(0));}

float blurRadius(float z, vec2 optics) {
  return z>0.0 ? optics.x/z-optics.y : 0.0;
}
float defocus(float radius) {return smoothstep(0.75,3.0,abs(radius));}

// A defocused pixel integrates a disk of rays. Pool nearby measurements
// before temporal clipping, never across a focused silhouette. The kernel
// has a one-sensor-pixel standard deviation and preserves constant light.
vec3 reconstruct(ivec2 p,int i,ivec2 size,float radius,float weight) {
  vec3 centre=rgb(i);
  if (weight<=0) return centre;
  const float kernel[5]=float[5](1,4,6,4,1);
  vec3 sum=vec3(0);
  float total=0;
  for (int y=-2;y<=2;y++) for (int x=-2;x<=2;x++) {
    ivec2 t=clamp(p+ivec2(x,y),ivec2(0),size-1);
    int j=t.y*size.x+t.x;
    float r=blurRadius(depths[j],lens.xy);
    float w=kernel[x+2]*kernel[y+2]*(1-smoothstep(0.25,0.75,abs(r-radius)));
    sum+=w*rgb(j);
    total+=w;
  }
  return mix(centre,sum/total,weight);
}

vec4 resolveHistory(ivec2 p,int i,ivec2 size,out vec2 evidence) {
  evidence=vec2(0);
  float radiusPx=blurRadius(depths[i],lens.xy);
  float soft=defocus(radiusPx);
  vec3 current=reconstruct(p,i,size,radiusPx,soft);
  vec4 fresh=vec4(current,1);
  uint id=ids[i];
  if (dims.z<2u || id==0u || id>=dims.w || depths[i]<=0) return fresh;
  Pose m=poses[id];
  if (m.previous.x==0u) return fresh;
  vec2 screen=(2*vec2(p)+1)/vec2(size)-1;
  vec3 ray=fwd.xyz+rightAxis.xyz*(screen.x*fwd.w*eye.w)-up.xyz*(screen.y*eye.w);
  vec4 hit=vec4(eye.xyz+ray*depths[i],1);
  vec3 delta=vec3(dot(m.x,hit),dot(m.y,hit),dot(m.z,hit))-oldEye.xyz;
  float z=dot(delta,oldFwd.xyz);
  if (z<=oldFwd.w || z>=oldRight.w) return fresh;
  float refocus=abs(blurRadius(z,lens.zw)-radiusPx);
  if (refocus>=0.75) return fresh;
  vec2 q=(vec2(size)-1)*0.5+vec2(dot(delta,oldRight.xyz),-dot(delta,oldUp.xyz))*
         (float(size.y)/(2*z*oldEye.w));
  if (any(lessThanEqual(q,vec2(-1))) || any(greaterThanEqual(q,vec2(size)))) return fresh;
  ivec2 cell=ivec2(floor(q));
  vec2 f=fract(q);
  float support=0,age=1;
  vec3 prior=vec3(0);
  for (int y=0;y<2;y++) for (int x=0;x<2;x++) {
    ivec2 tap=cell+ivec2(x,y);
    if (any(lessThan(tap,ivec2(0))) || any(greaterThanEqual(tap,size))) continue;
    float w=(x==0?1-f.x:f.x)*(y==0?1-f.y:f.y);
    if (w<=0) continue;
    History h=past[tap.y*size.x+tap.x];
    if (floatBitsToUint(h.nId.w)!=m.previous.x || h.dyeZ.w<=0 ||
        abs(h.dyeZ.w-z)>max(0.001,0.012*z)) continue;
    vec3 a=normals[i].xyz,b=h.nId.xyz;
    float ab=dot(a,b),aa=dot(a,a),bb=dot(b,b);
    if (ab<=0 || min(aa,bb)<=0.01 || ab*ab<=mix(0.36,0.04,soft)*aa*bb) continue;
    vec3 change=dye[i].xyz-h.dyeZ.xyz;
    if (dot(change,change)>mix(0.04,0.16,soft)) continue;
    prior+=w*h.rgbAge.xyz;
    support+=w;
    age=max(age,h.rgbAge.w);
  }
  if (support<0.35) return fresh;
  prior/=support;
  age=min(float(dims.z),age+1);
  float contrast=dot(abs(prior-current),vec3(1))/(dot(prior+current,vec3(1))+0.035);
  // Pre-clipping linear-light innovation. Only include validated, motion-
  // compensated pairs. Film grain and intentional focus pulls must not vote.
  // Leave settled pixels alone. Reducing their sample count can introduce
  // shimmer on a stationary prop even if the rest of the frame is moving.
  // A large radiance change can still request rays without any motion.
  float travel=length(q-vec2(p));
  if (refocus<0.1 && (travel>0.03 || contrast>=0.025))
    evidence=vec2(min(contrast*contrast,0.16),1);
  float trust=min(1.0,support)*(1-1/age)*clamp((0.45-contrast)*3.5,0,1)*
              (1-smoothstep(0.1,0.75,refocus))/(1+travel*mix(0.055,0.01,soft));
  if (trust<=0) return fresh;
  vec3 sum=vec3(0),sq=vec3(0);
  // Clip in a neighbourhood commensurate with the projected pupil.
  int stride=1+int(round(soft*float(film.w)*min(2.0,abs(radiusPx)*0.5)));
  for (int y=-1;y<=1;y++) for (int x=-1;x<=1;x++) {
    ivec2 t=clamp(p+stride*ivec2(x,y),ivec2(0),size-1);
    vec3 c=rgb(t.y*size.x+t.x);
    sum+=c;
    sq+=c*c;
  }
  vec3 mean=sum/9,radius=up.w*sqrt(max(vec3(0),sq/9-mean*mean));
  vec3 target=clamp(prior,min(current-radius/3,mean-radius),max(current+radius/3,mean+radius));
  return vec4(current+trust*(target-current),age);
}

// Sharpen only the delivered copy. History stores the unsharpened result.
vec3 detail(ivec2 p,int i,ivec2 size) {
  vec4 c=nextFrame[i].rgbAge;
  if (c.w<=1 || any(equal(p,ivec2(0))) || any(equal(p,size-1))) return c.xyz;
  vec3 sum=vec3(0),lo=c.xyz,hi=lo;
  int count=0;
  for (int y=-1;y<=1;y++) for (int x=-1;x<=1;x++) {
    int j=i+y*size.x+x;
    if (ids[i]!=ids[j]) continue;
    vec3 v=nextFrame[j].rgbAge.xyz;
    sum+=v;
    lo=min(lo,v); hi=max(hi,v);
    count++;
  }
  if (count<5) return c.xyz;
  vec3 bound=min(abs(c.xyz-rgb(i)),0.12*c.xyz+0.0008);
  float sharp=1-defocus(blurRadius(depths[i],lens.xy));
  return clamp(c.xyz+sharp*clamp(0.75*(c.xyz-sum/float(count)),-bound,bound),lo,hi);
}

const vec3 luma=vec3(0.2126,0.7152,0.0722);
vec3 applyGrade(vec3 rgbIn) {
  if (gradeLiftActive.w<=0.5) return rgbIn;
  vec3 c=max(max(rgbIn,vec3(0.0))*gradeGainSat.xyz+gradeLiftActive.xyz,vec3(0.0));
  vec3 invG=gradeInvGammaContrast.xyz;
  if (any(notEqual(invG,vec3(1.0)))) {
    c=vec3(
      c.r>0.0 ? pow(c.r,invG.r) : 0.0,
      c.g>0.0 ? pow(c.g,invG.g) : 0.0,
      c.b>0.0 ? pow(c.b,invG.b) : 0.0
    );
  }
  float contrast=gradeInvGammaContrast.w;
  if (contrast!=1.0) {
    c=vec3(
      c.r>0.0 ? 0.18*pow(c.r*(1.0/0.18),contrast) : 0.0,
      c.g>0.0 ? 0.18*pow(c.g*(1.0/0.18),contrast) : 0.0,
      c.b>0.0 ? 0.18*pow(c.b*(1.0/0.18),contrast) : 0.0
    );
  }
  float sat=gradeGainSat.w;
  if (sat!=1.0) {
    float lum=dot(c,luma);
    c=max(vec3(0.0),vec3(lum)+sat*(c-vec3(lum)));
  }
  return c;
}
vec3 mapFilm(vec3 rgbIn) {
  vec3 c=max(rgbIn,vec3(0));
  if (film.x==0u) return clamp(c*(2.51*c+0.03)/(c*(2.43*c+0.59)+0.14),0,1);
  bool punchy=film.x==2u;
  c*=punchy?1.56:1.48;
  vec3 v=vec3(dot(c,vec3(0.842479062,0.078433600,0.079223745)),
              dot(c,vec3(0.042328242,0.878468636,0.079166127)),
              dot(c,vec3(0.042375655,0.078433600,0.879142974)));
  v=clamp((log2(max(v,vec3(1e-10)))+12.47393)/16.5,0,1);
  vec3 v2=v*v,v4=v2*v2;
  precise vec3 t=15.5*v4*v2-40.14*v4*v+31.96*v4-6.868*v2*v+0.4298*v2+0.1191*v-0.00232;
  vec3 o=vec3(dot(t,vec3(1.196879005,-0.098020881,-0.099029744)),
              dot(t,vec3(-0.052896852,1.151903130,-0.098961177)),
              dot(t,vec3(-0.052971636,-0.098043450,1.151073673)));
  o=pow(clamp(o,0,1),vec3(punchy?1.36:1.28));
  float y=dot(o,luma);
  return pow(clamp(y+(punchy?1.35:1.28)*(o-y),0,1),vec3(2.2));
}
float randomUnit(inout uint r) {
  r^=r<<13; r^=r>>17; r^=r<<5;
  return float(r>>8)/16777216.0;
}
shared vec2 residuals[64];
#ifdef LIGHT_VARIANCE
shared float lighting[64];
#endif
uint displayPixel(int i) {
  vec3 c=outputPixels[i].xyz;
  if (any(isnan(c)) || any(isinf(c))) atomicOr(film.z,1u);
  // Negative zero must encode black even if max(-0, 0) preserves the sign.
  uvec3 bits=floatBitsToUint(max(c,vec3(0))) & 0x7fffffffu;
  uvec3 code=uvec3(0);
  for (uint step=128u;step>0u;step>>=1u) {
    uvec3 test=code+step;
    uvec3 edge=uvec3(srgbStart[test.r],srgbStart[test.g],srgbStart[test.b]);
    code+=uvec3(greaterThanEqual(bits,edge))*step;
  }
  return code.r | (code.g<<8u) | (code.b<<16u);
}
void main() {
  int pass=stepBand.x, band=stepBand.y;
  ivec2 p=ivec2(gl_GlobalInvocationID.xy);
  ivec2 sensor=ivec2(dims.xy);
  ivec2 size=pass==0 ? sensor : sensor/int(film.w);
  if (pass==7) {
    // Pack the entire scanline stream, with no row padding on odd widths.
    int stride=(size.x+3)/4;
    int j=p.y*stride+p.x, k=4*j, n=size.x*size.y;
    if (p.x>=stride || k>=n) return;
    uint a=displayPixel(k);
    uint b=k+1<n ? displayPixel(k+1) : 0u;
    uint c=k+2<n ? displayPixel(k+2) : 0u;
    uint d=k+3<n ? displayPixel(k+3) : 0u;
    reducedIds[3*j]=a | (b<<24u);
    if (k+1<n) reducedIds[3*j+1]=(b>>8u) | (c<<16u);
    if (k+2<n) reducedIds[3*j+2]=(c>>16u) | (d<<8u);
    return;
  }
  ivec2 small=(size+3)/4;
  ivec2 extent=(pass>=2 && pass<=4)?small:size;
  bool inside=all(lessThan(p,extent));
  int i=p.y*extent.x+p.x;
  if (pass==0) {
    vec2 evidence=vec2(0);
    if (inside) {
      if (any(isnan(clean[i].xyz)) || any(isinf(clean[i].xyz))) atomicOr(film.z,1u);
      nextFrame[i]=History(resolveHistory(p,i,size,evidence),vec4(dye[i].xyz,depths[i]),
                           vec4(normals[i].xyz,uintBitsToFloat(ids[i])));
    }
    if (grade.w>0.0) {
      // One 8x8 finish group feeds two 4x8 trace groups. All lanes
      // participate, including padding on the last row and column.
      int lane=int(gl_LocalInvocationIndex);
      residuals[lane]=evidence;
#ifdef LIGHT_VARIANCE
      lighting[lane]=inside && evidence.y>0.0 ? dye[i].w : 0.0;
#endif
      barrier();
      if (inside && (lane==0 || lane==4)) {
        vec2 sum=vec2(0);
        for(int y=0;y<8;y++) for(int x=0;x<4;x++)
          sum+=residuals[lane+y*8+x];
        int tile=(p.y/8)*((size.x+3)/4)+p.x/4;
        float count=float(min(size.x-p.x,4)*min(size.y-p.y,8));
        float error=sqrt(sum.x/max(sum.y,1));
        // Short peak hold limits oscillation when extra rays calm a tile.
        if (grade.w>1 && sum.y>0) {
          vec4 prev=light[tile];
          if (prev.w==float(ids[i]) && abs(depths[i]-prev.z)<0.025*depths[i])
            error=max(error,prev.x*0.85);
        }
        light[tile]=vec4(error,sum.y/count,depths[i],float(ids[i]));
#ifdef LIGHT_VARIANCE
        float variance=0.0;
        for(int y=0;y<8;y++) for(int x=0;x<4;x++)
          variance+=lighting[lane+y*8+x];
        float spread=variance<0.0 || sum.y==0.0 ? -1.0 : sqrt(variance/sum.y);
        light[tile+((size.x+3)/4)*((size.y+7)/8)]=vec4(spread,0,0,0);
#endif
      }
    }
    return;
  }
  if (!inside) return;
  if (pass==1) {
    if (film.w==1u) {
      outputPixels[i]=vec4(applyGrade(detail(p,i,size)),1);
    } else {
      // Match modeling_pixel_resolve_nim. Average linear light. Resolve
      // identity by coverage, nearest foreground depth, then scan order.
      int base=2*(p.y*sensor.x+p.x);
      ivec4 taps=ivec4(base,base+1,base+sensor.x,base+sensor.x+1);
      int best=base,votes=0;
      vec3 mean=vec3(0);
      for (int k=0;k<4;k++) {
        int j=taps[k],count=0;
        mean+=0.25*detail(2*p+ivec2(k%2,k/2),j,sensor);
        for (int t=0;t<4;t++) if (ids[taps[t]]==ids[j]) count++;
        if (count>votes || (count==votes && ids[j]!=0u &&
            (ids[best]==0u || depths[j]<depths[best]))) {
          best=j;
          votes=count;
        }
      }
      outputPixels[i]=vec4(applyGrade(mean),1);
      reducedZ[i]=depths[best];
      reducedIds[i]=ids[best];
    }
  } else if (pass==2) {
    float thresh=gradeExtra.x>0.0 ? gradeExtra.x : 0.95;
    vec3 c=vec3(0);
    for (int y=0;y<4;y++) for(int x=0;x<4;x++) {
      ivec2 q=p*4+ivec2(x,y);
      if (all(lessThan(q,size))) c+=min(max(outputPixels[q.y*size.x+q.x].xyz-thresh,vec3(0)),vec3(glowLimit))/16;
    }
    light[i]=vec4(c,0);
  } else if (pass==3 || pass==4) {
    vec3 sum=vec3(0);
    int radius=radii[band];
    for (int k=-glowReach*radius;k<=glowReach*radius;k++) {
      int offset=pass==3 ? p.y*small.x+clamp(p.x+k,0,small.x-1) :
                           clamp(p.y+k,0,small.y-1)*small.x+p.x;
      sum+=(pass==3 ? light[offset].xyz : tmp[offset].xyz)*taps[band*glowWide+abs(k)];
    }
    if (pass==3) tmp[i]=vec4(sum,0); else light[i]=vec4(sum,0);
  } else if (pass==5) {
    ivec2 a=p/4,b=min(a+1,small-1);
    vec2 f=vec2(p%4)*0.25;
    vec3 g=mix(mix(light[a.y*small.x+a.x].xyz,light[a.y*small.x+b.x].xyz,f.x),
               mix(light[b.y*small.x+a.x].xyz,light[b.y*small.x+b.x].xyz,f.x),f.y);
    vec3 c=outputPixels[i].xyz+g*grade.x;
    float strength=grade.y*(band==1?0.55:(band==2?0.45:0.0));
    outputPixels[i].xyz=c+vec3(1,0.28,0.05)*(strength*dot(g,luma)/(1+dot(c,luma)*0.65));
  } else {
    vec3 c=mapFilm(outputPixels[i].xyz);
    if (grade.z>0) {
      uint seed=(uint(i)+1u)*747796405u^(film.y*2891336453u+0x9e3779b9u);
      float a=randomUnit(seed);
      float noise=a+randomUnit(seed)-1;
      float y=clamp(dot(c,luma),0,1);
      c=clamp(c+noise*grade.z*sqrt(max(0,y*(1-y)))*2,0,1);
    }
    outputPixels[i]=vec4(c,1);
  }
}
