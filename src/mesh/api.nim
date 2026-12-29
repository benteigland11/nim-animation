## G5-MESH Public Boundary (SPEC §13).
##
## Owns: src/mesh/
## Re-exports:
## - `geometry`: Indexed TriangleMesh, validation, reflection/normal-safe transforms,
##               procedural generators (`makeBoxMesh`, `makeUvSphereMesh`, `makeCylinderMesh`,
##               `makeTorusMesh`, `makeGantryHeadMesh`), SHA-256 provenance.
## - `bvh`: Flat-array ORC-friendly binned-SAH BVH + Möller–Trumbore ray-triangle intersector.
## - `gltf`: glTF 2.0 subset importer & exporter with embedded base64 buffers.
## - `rig`: Quaternions + multi-turn SLERP, flat parent-index Rig/Sockets, world binding,
##          and analytic two-link IK with pole vector & joint limits.
## - `pbr`: GGX microfacet PBR material profile, HDR + ACES filmic display transform,
##          and BVH-accelerated PBR mesh scene renderer.
##
## Pure Nim stdlib, zero GL/EGL dependencies, zero shared mutable globals.

import ./geometry
import ./bvh
import ./gltf
import ./rig
import ./pbr

export geometry, bvh, gltf, rig, pbr
