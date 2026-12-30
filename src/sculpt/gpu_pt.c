#define _POSIX_C_SOURCE 200809L
#define GL_GLEXT_PROTOTYPES 1
#include "gpu_pt.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/gl.h>
#include <GL/glext.h>

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef EGL_PLATFORM_SURFACELESS_MESA
#define EGL_PLATFORM_SURFACELESS_MESA 0x31DD
#endif
#ifndef EGL_PLATFORM_DEVICE_EXT
#define EGL_PLATFORM_DEVICE_EXT 0x313F
#endif

static void pt_copy_str(char *dst, size_t cap, const char *src) {
  if (!dst || cap == 0) return;
  if (!src) { dst[0] = '\0'; return; }
  size_t len = strlen(src);
  if (len >= cap) len = cap - 1;
  memcpy(dst, src, len);
  dst[len] = '\0';
}

static int pt_icontains(const char *hay, const char *ndl) {
  if (!hay || !ndl || !*ndl) return 0;
  size_t n = strlen(ndl);
  for (const char *p = hay; *p; p++) {
    size_t i = 0;
    while (i < n && p[i] && tolower((unsigned char)p[i]) == tolower((unsigned char)ndl[i])) i++;
    if (i == n) return 1;
  }
  return 0;
}

static int pt_is_sw(const char *r) {
  return !r || !*r || pt_icontains(r, "llvmpipe") || pt_icontains(r, "softpipe") ||
         pt_icontains(r, "swrast") || pt_icontains(r, "lavapipe");
}

static int pt_score(const char *r) {
  if (pt_is_sw(r)) return 10;
  if (pt_icontains(r, "7900 xtx")) return 120;
  if (pt_icontains(r, "7900 xt")) return 110;
  if (pt_icontains(r, "navi") || pt_icontains(r, "rx ") || pt_icontains(r, "rtx") || pt_icontains(r, "geforce")) return 100;
  return 50;
}

typedef struct {
  EGLDisplay dpy;
  EGLContext ctx;
  EGLSurface surf;
  int inited;
} PtEgl;

static void pt_close_egl(PtEgl *e, SculptGpuLedger *ledger) {
  if (!e) return;
  if (e->dpy != EGL_NO_DISPLAY && e->inited) {
    eglMakeCurrent(e->dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
  }
  if (e->surf != EGL_NO_SURFACE && e->dpy != EGL_NO_DISPLAY) {
    eglDestroySurface(e->dpy, e->surf);
    if (ledger) ledger->surfaces_destroyed++;
    e->surf = EGL_NO_SURFACE;
  }
  if (e->ctx != EGL_NO_CONTEXT && e->dpy != EGL_NO_DISPLAY) {
    eglDestroyContext(e->dpy, e->ctx);
    if (ledger) ledger->contexts_destroyed++;
    e->ctx = EGL_NO_CONTEXT;
  }
  if (e->dpy != EGL_NO_DISPLAY && e->inited) {
    eglTerminate(e->dpy);
    if (ledger) ledger->displays_destroyed++;
    e->inited = 0;
  }
  e->dpy = EGL_NO_DISPLAY;
}

static int pt_open_dpy(EGLDisplay dpy, const char *plat, int32_t idx, int32_t cnt,
                       PtEgl *out_e, SculptGpuDevice *out_info, SculptGpuLedger *ledger,
                       char *err, int32_t err_cap) {
  PtEgl e = { dpy, EGL_NO_CONTEXT, EGL_NO_SURFACE, 0 };
  if (dpy == EGL_NO_DISPLAY) return 0;
  EGLint maj = 0, min = 0;
  if (!eglInitialize(dpy, &maj, &min)) return 0;
  e.inited = 1;
  if (ledger) ledger->displays_created++;
  if (!eglBindAPI(EGL_OPENGL_API)) { pt_close_egl(&e, ledger); return 0; }
  EGLConfig cfg = NULL;
  EGLint n = 0;
  EGLint a_pbuf[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_NONE };
  EGLint a_any[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_NONE };
  if (!eglChooseConfig(dpy, a_pbuf, &cfg, 1, &n) || n < 1) {
    n = 0;
    if (!eglChooseConfig(dpy, a_any, &cfg, 1, &n) || n < 1) { pt_close_egl(&e, ledger); return 0; }
  }
  EGLint ca[] = { EGL_CONTEXT_MAJOR_VERSION, 4, EGL_CONTEXT_MINOR_VERSION, 3,
                  EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT, EGL_NONE };
  e.ctx = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, ca);
  if (e.ctx == EGL_NO_CONTEXT) { pt_close_egl(&e, ledger); return 0; }
  if (ledger) ledger->contexts_created++;
  if (!eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, e.ctx)) {
    EGLint pb[] = { EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE };
    e.surf = eglCreatePbufferSurface(dpy, cfg, pb);
    if (e.surf == EGL_NO_SURFACE) { pt_close_egl(&e, ledger); return 0; }
    if (ledger) ledger->surfaces_created++;
    if (!eglMakeCurrent(dpy, e.surf, e.surf, e.ctx)) { pt_close_egl(&e, ledger); return 0; }
  }
  memset(out_info, 0, sizeof(*out_info));
  pt_copy_str(out_info->vendor, sizeof(out_info->vendor), (const char *)glGetString(GL_VENDOR));
  pt_copy_str(out_info->renderer, sizeof(out_info->renderer), (const char *)glGetString(GL_RENDERER));
  pt_copy_str(out_info->platform, sizeof(out_info->platform), plat);
  out_info->is_software = pt_is_sw(out_info->renderer);
  out_info->is_discrete = (!out_info->is_software && pt_score(out_info->renderer) >= 100);
  out_info->device_index = idx;
  out_info->candidate_count = cnt;
  GLint64 ssbo_max = 0;
  glGetInteger64v(GL_MAX_SHADER_STORAGE_BLOCK_SIZE, &ssbo_max);
  out_info->max_ssbo_bytes = (int64_t)ssbo_max;
  while (glGetError() != GL_NO_ERROR) {}
  *out_e = e;
  (void)err; (void)err_cap;
  return 1;
}

int32_t sculpt_gpu_init(SculptGpuPt *pt, int32_t prefer_hardware, int32_t force_device_idx,
                        SculptGpuLedger *ledger, char *err_buf, int32_t err_cap) {
  memset(pt, 0, sizeof(*pt));
  const char *force_sw = getenv("LIBGL_ALWAYS_SOFTWARE");
  int want_hw = prefer_hardware && !(force_sw && strcmp(force_sw, "1") == 0);

  PFNEGLQUERYDEVICESEXTPROC qDevs = (PFNEGLQUERYDEVICESEXTPROC)eglGetProcAddress("eglQueryDevicesEXT");
  PFNEGLGETPLATFORMDISPLAYEXTPROC getPlat = (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");

  PtEgl best_e = { EGL_NO_DISPLAY, EGL_NO_CONTEXT, EGL_NO_SURFACE, 0 };
  SculptGpuDevice best_info;
  memset(&best_info, 0, sizeof(best_info));
  int best_score = -1;

  if (want_hw && qDevs && getPlat) {
    EGLDeviceEXT devs[16];
    EGLint ndev = 0;
    if (qDevs(16, devs, &ndev) && ndev > 0) {
      for (int i = 0; i < ndev; i++) {
        if (force_device_idx >= 0 && i != force_device_idx) continue;
        EGLDisplay dpy = getPlat(EGL_PLATFORM_DEVICE_EXT, devs[i], NULL);
        PtEgl cand_e;
        SculptGpuDevice cand_info;
        if (pt_open_dpy(dpy, "egl-device-hw", i, ndev, &cand_e, &cand_info, ledger, err_buf, err_cap)) {
          int sc = pt_score(cand_info.renderer);
          if (sc > best_score) {
            if (best_score >= 0) pt_close_egl(&best_e, ledger);
            best_e = cand_e;
            best_info = cand_info;
            best_score = sc;
          } else {
            pt_close_egl(&cand_e, ledger);
          }
        }
      }
    }
  }

  if (best_score < 0 && getPlat) {
    EGLDisplay dpy = getPlat(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    if (pt_open_dpy(dpy, "egl-surfaceless", 0, 1, &best_e, &best_info, ledger, err_buf, err_cap)) {
      best_score = pt_score(best_info.renderer);
    }
  }
  if (best_score < 0) {
    pt_copy_str(err_buf, (size_t)err_cap, "No EGL OpenGL 4.3+ compute device available");
    return 1;
  }

  eglMakeCurrent(best_e.dpy, best_e.surf, best_e.surf, best_e.ctx);
  pt->display = best_e.dpy;
  pt->context = best_e.ctx;
  pt->surface = best_e.surf;
  pt->info = best_info;
  pt->active = 1;
  glGenQueries(1, &pt->timer_query);
  if (pt->timer_query != 0 && ledger) ledger->queries_created++;
  return 0;
}

// Reading card memory from the host is slow, a word at a time over the bus. Let
// the card copy into host memory first, and read that.
static void pt_fetch(SculptGpuPt *pt, GLuint source, int64_t bytes, void *dst) {
  if (bytes >= 262144 && bytes > pt->staging_cap) {
    if (pt->staging) glDeleteBuffers(1, &pt->staging);
    pt->staging = 0; pt->staging_cap = 0; pt->staging_map = NULL;
    const GLbitfield how = GL_MAP_READ_BIT | GL_MAP_PERSISTENT_BIT | GL_MAP_COHERENT_BIT;
    glGenBuffers(1, &pt->staging);
    glBindBuffer(GL_COPY_WRITE_BUFFER, pt->staging);
    glBufferStorage(GL_COPY_WRITE_BUFFER, (GLsizeiptr)bytes, NULL, how | GL_CLIENT_STORAGE_BIT);
    pt->staging_map = glMapBufferRange(GL_COPY_WRITE_BUFFER, 0, (GLsizeiptr)bytes, how);
    if (pt->staging_map) pt->staging_cap = bytes;
    else {
      // Out of mappable memory. The plain way below still works.
      glDeleteBuffers(1, &pt->staging);
      pt->staging = 0;
      while (glGetError() != GL_NO_ERROR) {}
    }
  }
  if (bytes < 262144 || !pt->staging_map) {
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, source);
    glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)bytes, dst);
    return;
  }
  glBindBuffer(GL_COPY_READ_BUFFER, source);
  glBindBuffer(GL_COPY_WRITE_BUFFER, pt->staging);
  glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT);
  glCopyBufferSubData(GL_COPY_READ_BUFFER, GL_COPY_WRITE_BUFFER, 0, 0, (GLsizeiptr)bytes);
  glMemoryBarrier(GL_CLIENT_MAPPED_BUFFER_BARRIER_BIT);
  glFinish();
  memcpy(dst, pt->staging_map, (size_t)bytes);
}

#include "gpu_finish.inc"  /* shared film passes, temporal sampling map and bounded RGB8 readback */

void sculpt_gpu_destroy(SculptGpuPt *pt, SculptGpuLedger *ledger) {
  if (!pt || !pt->active) return;
  eglMakeCurrent((EGLDisplay)pt->display, (EGLSurface)pt->surface, (EGLSurface)pt->surface, (EGLContext)pt->context);
  sculpt_finish_close(pt,ledger);
  if (pt->staging) glDeleteBuffers(1, &pt->staging);
  pt->staging = 0;
  pt->staging_cap = 0;
  pt->staging_map = NULL;
  if (pt->timer_query != 0) {
    glDeleteQueries(1, &pt->timer_query);
    if (ledger) ledger->queries_destroyed++;
    pt->timer_query = 0;
  }
  for (int i = 0; i < SCULPT_GPU_MAX_SSBOS; i++) {
    if (pt->ssbos[i] != 0) {
      glDeleteBuffers(1, &pt->ssbos[i]);
      if (ledger) ledger->buffers_destroyed++;
      pt->ssbos[i] = 0;
      pt->ssbo_caps[i] = 0;
    }
  }
  if (pt->refit_program) {
    glDeleteProgram(pt->refit_program);
    if (ledger) ledger->programs_destroyed++;
    pt->refit_program = 0;
  }
  if (pt->program != 0) {
    glDeleteProgram(pt->program);
    if (ledger) ledger->programs_destroyed++;
    pt->program = 0;
  }
  PtEgl e = { (EGLDisplay)pt->display, (EGLContext)pt->context, (EGLSurface)pt->surface, 1 };
  pt_close_egl(&e, ledger);
  pt->display = NULL;
  pt->context = NULL;
  pt->surface = NULL;
  pt->active = 0;
}

int32_t sculpt_gpu_compile(SculptGpuPt *pt, const char *glsl_src,
                           SculptGpuLedger *ledger, char *err_buf, int32_t err_cap) {
  if (!pt || !pt->active || !glsl_src) return 1;
  eglMakeCurrent((EGLDisplay)pt->display, (EGLSurface)pt->surface, (EGLSurface)pt->surface, (EGLContext)pt->context);
  GLuint sh = glCreateShader(GL_COMPUTE_SHADER);
  glShaderSource(sh, 1, &glsl_src, NULL);
  glCompileShader(sh);
  GLint ok = 0;
  glGetShaderiv(sh, GL_COMPILE_STATUS, &ok);
  if (!ok) {
    glGetShaderInfoLog(sh, err_cap, NULL, err_buf);
    glDeleteShader(sh);
    return 2;
  }
  GLuint prog = glCreateProgram();
  glAttachShader(prog, sh);
  glLinkProgram(prog);
  glDeleteShader(sh);
  glGetProgramiv(prog, GL_LINK_STATUS, &ok);
  if (!ok) {
    glGetProgramInfoLog(prog, err_cap, NULL, err_buf);
    glDeleteProgram(prog);
    return 3;
  }
  if (pt->program != 0) {
    glDeleteProgram(pt->program);
    if (ledger) ledger->programs_destroyed++;
  }
  pt->program = prog;
  if (ledger) ledger->programs_created++;
  return 0;
}

int32_t sculpt_gpu_upload_ssbo(SculptGpuPt *pt, int32_t slot, const void *data, int64_t bytes,
                               SculptGpuLedger *ledger, char *err_buf, int32_t err_cap) {
  if (!pt || !pt->active || slot < 0 || slot >= SCULPT_GPU_MAX_SSBOS) return 1;
  eglMakeCurrent((EGLDisplay)pt->display, (EGLSurface)pt->surface, (EGLSurface)pt->surface, (EGLContext)pt->context);
  int64_t alloc_bytes = bytes > 0 ? bytes : 16;
  if (pt->ssbos[slot] == 0) {
    glGenBuffers(1, &pt->ssbos[slot]);
    if (ledger) ledger->buffers_created++;
    pt->ssbo_caps[slot] = 0;
  }
  glBindBuffer(GL_SHADER_STORAGE_BUFFER, pt->ssbos[slot]);
  if (alloc_bytes > pt->ssbo_caps[slot]) {
    // Geometry that is patched in place gets spare room, so that a few more
    // vertices do not mean a new buffer and sending everything again.
    int spare = data && (slot == 6 || slot == 7 || slot == 12);
    if (spare) {
      GLint64 most = 0;
      glGetInteger64v(GL_MAX_SHADER_STORAGE_BLOCK_SIZE, &most);
      int64_t roomy = (alloc_bytes + alloc_bytes / 16 + 65536) & ~(int64_t)15;
      if (roomy <= most) alloc_bytes = roomy;
    }
    glBufferData(GL_SHADER_STORAGE_BUFFER, (GLsizeiptr)alloc_bytes, spare ? NULL : data, GL_DYNAMIC_DRAW);
    if (spare) glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)bytes, data);
    pt->ssbo_caps[slot] = alloc_bytes;
  } else if (data && bytes > 0) {
    glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)bytes, data);
  }
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, (GLuint)slot, pt->ssbos[slot]);
  GLenum err = glGetError();
  if (err != GL_NO_ERROR) {
    snprintf(err_buf, (size_t)err_cap, "GL upload error 0x%x on slot %d", (unsigned)err, slot);
    return 4;
  }
  return 0;
}

// Rebind even a clean stream. Film output aliases the binding points but
// owns separate buffers. Only a successful full upload establishes capacity.
int32_t sculpt_gpu_patch_floats(SculptGpuPt *pt, int32_t slot, const float *data, int64_t size,
                                const uint32_t *ranges, int32_t count, char *err_buf, int32_t err_cap) {
  if (!pt || !pt->active || (slot != 6 && slot != 7 && slot != 12) || !pt->ssbos[slot] ||
      size < 0 || size > pt->ssbo_caps[slot] / 4 || count < 0 ||
      (count && (!data || !ranges))) return 1;
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, (GLuint)slot, pt->ssbos[slot]);
  for (int i=0; i<count; ++i, ranges+=2) {
    int64_t first=ranges[0], end=ranges[1];
    if (first >= end || end > size) return 1;
    glBufferSubData(GL_SHADER_STORAGE_BUFFER, 4*first, 4*(end-first), data+first);
  }
  GLenum error=glGetError();
  if (error == GL_NO_ERROR) return 0;
  snprintf(err_buf, (size_t)err_cap, "GL geometry patch error 0x%x on slot %d", (unsigned)error, slot);
  return 4;
}

int32_t sculpt_gpu_alloc_ssbo(SculptGpuPt *pt, int32_t slot, int64_t bytes,
                              SculptGpuLedger *ledger, char *err_buf, int32_t err_cap) {
  return sculpt_gpu_upload_ssbo(pt, slot, NULL, bytes, ledger, err_buf, err_cap);
}

int32_t sculpt_gpu_refit(SculptGpuPt *pt, const char *source, const uint32_t *counts,
                         uint32_t batches, double *ms, SculptGpuLedger *ledger,
                         char *err_buf, int32_t err_cap) {
  if (!pt || !pt->active || !counts || !batches) return 1;
  if (!pt->refit_program) {
    GLuint tracer = pt->program;
    pt->program = 0;
    int rc = sculpt_gpu_compile(pt, source, ledger, err_buf, err_cap);
    pt->refit_program = pt->program;
    pt->program = tracer;
    if (rc) return rc;
  }
  glUseProgram(pt->refit_program);
  if (pt->timer_query) glBeginQuery(GL_TIME_ELAPSED, pt->timer_query);
  // The first batch writes primitives. Every following batch depends only on
  // lower levels. A workgroup barrier alone cannot order different groups.
  uint32_t offset = 0;
  for (uint32_t i = 0; i < batches; ++i) {
    uint32_t stride = i == 0 ? 5 : 1;
    for (uint32_t j = 0; j < counts[i]; ) {
      uint32_t n = counts[i] - j;
      if (n > 65535u * 128u) n = 65535u * 128u;
      glUniform4ui(0, offset, n, i, j);
      glDispatchCompute((n + 127u) / 128u, 1, 1);
      offset += stride * n;
      j += n;
    }
    glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT | GL_BUFFER_UPDATE_BARRIER_BIT);
  }
  if (pt->timer_query) {
    GLuint64 ns = 0;
    glEndQuery(GL_TIME_ELAPSED);
    glGetQueryObjectui64v(pt->timer_query, GL_QUERY_RESULT, &ns);
    *ms = (double)ns / 1.0e6;
  }
  GLenum error = glGetError();
  if (error == GL_NO_ERROR) return 0;
  snprintf(err_buf, (size_t)err_cap, "GL refit error 0x%x", (unsigned)error);
  return 4;
}

int32_t sculpt_gpu_submit(SculptGpuPt *pt, uint32_t gx, uint32_t gy, uint32_t rows,
                          int shared, int overlap_bands, char *err_buf, int32_t err_cap) {
  if (!pt || !pt->active || pt->program == 0 || rows == 0 || (shared && !pt->finish)) return 1;
  eglMakeCurrent((EGLDisplay)pt->display, (EGLSurface)pt->surface, (EGLSurface)pt->surface, (EGLContext)pt->context);
  glUseProgram(pt->program);
  for (int i = 0; i < SCULPT_GPU_MAX_SSBOS; i++) {
    if (pt->ssbos[i] != 0) glBindBufferBase(GL_SHADER_STORAGE_BUFFER, (GLuint)i, pt->ssbos[i]);
  }
  if (pt->timer_query != 0) glBeginQuery(GL_TIME_ELAPSED, pt->timer_query);
  if (shared) bind_finish(pt);
  // A long single dispatch can trip the display driver's watchdog.
  // Only the tracer is banded. Guides and filtered images stay whole.
  for (uint32_t start=0;start<gy;start+=rows) {
    uint32_t count=gy-start<rows?gy-start:rows;
    glUniform1ui(0,start);
    glDispatchCompute(gx,count,1);
    if (start+count<gy) {
      // Preserve the per-dispatch limit. The adaptive shader also updates
      // the same three work counters across consecutive dispatches.
      glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT);
      if (overlap_bands>0 && gy-start<=(uint32_t)overlap_bands*rows) glFlush();
      else glFinish();
    }
  }
  glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT | GL_BUFFER_UPDATE_BARRIER_BIT);
  if (pt->timer_query != 0) glEndQuery(GL_TIME_ELAPSED);
  if (overlap_bands>0) glFlush();
  if (glGetError() != GL_NO_ERROR) {
    glFinish();
    pt_copy_str(err_buf, (size_t)err_cap, "GL submit error");
    return 1;
  }
  return 0;
}

int32_t sculpt_gpu_wait(SculptGpuPt *pt, int shared, double *out_gpu_ms,
                        char *err_buf, int32_t err_cap) {
  if (pt->timer_query != 0) {
    GLuint64 ns = 0;
    glGetQueryObjectui64v(pt->timer_query, GL_QUERY_RESULT, &ns);
    if (out_gpu_ms) *out_gpu_ms = (double)ns / 1.0e6;
  }
  if (shared) glFinish();
  GLenum err = glGetError();
  if (err != GL_NO_ERROR) {
    snprintf(err_buf, (size_t)err_cap, "GL dispatch error 0x%x", (unsigned)err);
    return 4;
  }
  return 0;
}

int32_t sculpt_gpu_readback_ssbo(SculptGpuPt *pt, int32_t slot, void *dst, int64_t bytes,
                                 char *err_buf, int32_t err_cap) {
  if (!pt || !pt->active || slot < 0 || slot >= SCULPT_GPU_MAX_SSBOS || pt->ssbos[slot] == 0) return 1;
  eglMakeCurrent((EGLDisplay)pt->display, (EGLSurface)pt->surface, (EGLSurface)pt->surface, (EGLContext)pt->context);
  pt_fetch(pt, pt->ssbos[slot], bytes, dst);
  GLenum err = glGetError();
  if (err != GL_NO_ERROR) {
    snprintf(err_buf, (size_t)err_cap, "GL readback error 0x%x on slot %d", (unsigned)err, slot);
    return 4;
  }
  return 0;
}

/* Vulkan exposes its uncertainty map to the GL history pass. */
void sculpt_gpu_ray_finish(SculptGpuPt *pt, GLuint map) {
  FinishGL *f=pt->finish;
  if(!f) return;
  f->rayMap=map;
  if(map) bind_finish(pt);
}
