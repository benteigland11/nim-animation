#version 450
layout(std140,binding=0) uniform Scene {
  float time;
  vec3 eye;
  vec3 lights[2];
} scene;
void main() {
  gl_Position = vec4(scene.eye + scene.lights[gl_VertexIndex%2], scene.time);
}
