// One BLAS contains either native triangles or procedural strand boxes,
// partitioned by opaque shadow mask (bit 0 = opaque blocker, bit 1 = non-opaque/unseen).
// The custom index is the offset in the existing Sculpt primitive stream.
layout(set=0,binding=14) uniform accelerationStructureEXT sceneTree;
HitInfo traceBvhMask(vec3 o,vec3 d,float tMin,float tMax,uint mask) {
  HitInfo hit;
  hit.piece=-1;
  hit.dist=tMax;
  hit.frontFace=true;
  if (tMin>=tMax) return hit;
  rayQueryEXT query;
  rayQueryInitializeEXT(query,sceneTree,gl_RayFlagsOpaqueEXT,mask,o,tMin,d,tMax);
  while (rayQueryProceedEXT(query)) {
    if (hasFibers && rayQueryGetIntersectionTypeEXT(query,false)==gl_RayQueryCandidateIntersectionAABBEXT) {
      int id=rayQueryGetIntersectionInstanceCustomIndexEXT(query,false)+
             rayQueryGetIntersectionPrimitiveIndexEXT(query,false);
      vec3 n;
      float u;
      float t=strandHit(tris[id],o,d,n,u);
      if (t>tMin && t<tMax && (rayQueryGetIntersectionTypeEXT(query,true)==gl_RayQueryCommittedIntersectionNoneEXT ||
          t<rayQueryGetIntersectionTEXT(query,true)))
        rayQueryGenerateIntersectionEXT(query,t);
    }
  }
  uint kind=rayQueryGetIntersectionTypeEXT(query,true);
  if (kind==gl_RayQueryCommittedIntersectionNoneEXT) return hit;
  hit.primitive=rayQueryGetIntersectionInstanceCustomIndexEXT(query,true)+
                rayQueryGetIntersectionPrimitiveIndexEXT(query,true);
  hit.dist=rayQueryGetIntersectionTEXT(query,true);
  hit.pos=o+d*hit.dist;
  GpuTri tr=tris[hit.primitive];
  hit.piece=int(floatBitsToUint(tr.v0Piece.w)&0x7fffffffu);
  if (kind==gl_RayQueryCommittedIntersectionGeneratedEXT) {
    float along;
    strandHit(tr,o,d,hit.normal,along);
    hit.geomNormal=hit.normal;
    hit.bary=vec2(along,0);
  } else {
    hit.bary=rayQueryGetIntersectionBarycentricsEXT(query,true);
    float u=hit.bary.x,v=hit.bary.y;
    vec3 gn=normalize(cross(tr.e1U0.xyz,tr.e2V0.xyz));
    vec3 sn=normalize(tr.n0U1.xyz*(1.0-u-v)+tr.n1V1.xyz*u+tr.n2U2.xyz*v);
    hit.frontFace=dot(sn,d)<=0.0;
    hit.normal=hit.frontFace ? sn : -sn;
    hit.geomNormal=dot(gn,hit.normal)>=0.0 ? gn : -gn;
  }
  return hit;
}

HitInfo traceBvh(vec3 o,vec3 d,float tMin,float tMax) {
  return traceBvhMask(o,d,tMin,tMax,255u);
}

// Fast hardware any-hit occlusion query with instance mask (1u = opaque blockers,
// 2u = glass/unseen/semi-transparent, 255u = everything). Box candidates still
// require the actual tapered-strand test.
bool blockedMask(vec3 o,vec3 d,float tMin,float tMax,uint mask) {
  if (tMin>=tMax) return false;
  rayQueryEXT q;
  rayQueryInitializeEXT(q,sceneTree,gl_RayFlagsTerminateOnFirstHitEXT|gl_RayFlagsOpaqueEXT,
                        mask,o,tMin,d,tMax);
  while (rayQueryProceedEXT(q)) {
    if (hasFibers && rayQueryGetIntersectionTypeEXT(q,false)==gl_RayQueryCandidateIntersectionAABBEXT) {
      int id=rayQueryGetIntersectionInstanceCustomIndexEXT(q,false)+rayQueryGetIntersectionPrimitiveIndexEXT(q,false);
      vec3 normal;
      float along;
      float t=strandHit(tris[id],o,d,normal,along);
      if (t>tMin && t<tMax) return true;
    }
  }
  return rayQueryGetIntersectionTypeEXT(q,true)!=gl_RayQueryCommittedIntersectionNoneEXT;
}

bool blocked(vec3 o,vec3 d,float tMin,float tMax) {
  return blockedMask(o,d,tMin,tMax,255u);
}
