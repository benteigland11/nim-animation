// Test-only Linux driver for a single dispatch, in a disposable process.
#define GL_GLEXT_PROTOTYPES 1
#include <EGL/egl.h>
#include <GL/glcorearb.h>
#include <stdio.h>
#include <math.h>
#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "failed line %d: %s\n", __LINE__, #expr); return 1; } } while (0)
int dispatch(const char *code, void *points, float *values, int n) {
  EGLDisplay d = eglGetDisplay(EGL_DEFAULT_DISPLAY);
  CHECK(eglInitialize(d, NULL, NULL));
  CHECK(eglBindAPI(EGL_OPENGL_API));
  EGLConfig config;
  EGLint count;
  EGLint attrs[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_NONE };
  CHECK(eglChooseConfig(d, attrs, &config, 1, &count) && count == 1);
  EGLint version[] = { EGL_CONTEXT_MAJOR_VERSION, 4, EGL_CONTEXT_MINOR_VERSION, 3, EGL_NONE };
  EGLContext ctx = eglCreateContext(d, config, EGL_NO_CONTEXT, version);
  CHECK(ctx != EGL_NO_CONTEXT);
  CHECK(eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, ctx));
  printf("GL %s on %s\n", glGetString(GL_VERSION), glGetString(GL_RENDERER));
  GLuint shader = glCreateShader(GL_COMPUTE_SHADER);
  glShaderSource(shader, 1, &code, NULL);
  glCompileShader(shader);
  GLint ok;
  char msg[4096];
  glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
  if (!ok) { glGetShaderInfoLog(shader, sizeof msg, NULL, msg); fprintf(stderr, "%s\n", msg); return 2; }
  GLuint program = glCreateProgram();
  glAttachShader(program, shader);
  glLinkProgram(program);
  glGetProgramiv(program, GL_LINK_STATUS, &ok);
  if (!ok) { glGetProgramInfoLog(program, sizeof msg, NULL, msg); fprintf(stderr, "%s\n", msg); return 3; }
  glUseProgram(program);
  GLuint b[2];
  glGenBuffers(2,b);
  for (int i=0;i<n;i++) values[i] = NAN;
  for (int i=0;i<2;i++) {
    glBindBuffer(GL_SHADER_STORAGE_BUFFER,b[i]);
    glBufferData(GL_SHADER_STORAGE_BUFFER, n*sizeof(float)*(i ? 1 : 4), i ? (void *)values : points, GL_DYNAMIC_COPY);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER,i,b[i]);
  }
  glDispatchCompute((n+63)/64,1,1);
  glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT);
  glGetBufferSubData(GL_SHADER_STORAGE_BUFFER,0,n*sizeof(float),values);
  CHECK(glGetError()==GL_NO_ERROR);
  glDeleteBuffers(2,b);
  glDeleteProgram(program);
  glDeleteShader(shader);
  eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
  eglDestroyContext(d,ctx);
  eglTerminate(d);
  return 0;
}
