#define _POSIX_C_SOURCE 200809L
#define GL_GLEXT_PROTOTYPES 1
#include "gl_session.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/glcorearb.h>

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#ifndef EGL_PLATFORM_SURFACELESS_MESA
#define EGL_PLATFORM_SURFACELESS_MESA 0x31DD
#endif

#ifndef EGL_PLATFORM_DEVICE_EXT
#define EGL_PLATFORM_DEVICE_EXT 0x313F
#endif

static double now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1.0e6;
}

static void copy_str(char *dst, size_t cap, const char *src) {
  if (cap == 0) return;
  if (!src) {
    dst[0] = '\0';
    return;
  }
  size_t len = strlen(src);
  if (len >= cap) len = cap - 1;
  memcpy(dst, src, len);
  dst[len] = '\0';
}

static void set_err(char *buf, int32_t cap, const char *msg) {
  if (!buf || cap <= 0) return;
  copy_str(buf, (size_t)cap, msg);
}

static int contains_icase(const char *haystack, const char *needle) {
  if (!haystack || !needle || !*needle) return 0;
  size_t nlen = strlen(needle);
  for (const char *p = haystack; *p; p++) {
    size_t i = 0;
    while (i < nlen && p[i] &&
           tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) {
      i++;
    }
    if (i == nlen) return 1;
  }
  return 0;
}

static int is_software_renderer(const char *r) {
  if (!r || !*r) return 1;
  return contains_icase(r, "llvmpipe") ||
         contains_icase(r, "softpipe") ||
         contains_icase(r, "swrast") ||
         contains_icase(r, "swiftshader") ||
         contains_icase(r, "lavapipe") ||
         contains_icase(r, "software") ||
         contains_icase(r, "microsoft basic render");
}

static int is_discrete_renderer(const char *r) {
  if (!r || !*r || is_software_renderer(r)) return 0;
  if (contains_icase(r, "navi") ||
      contains_icase(r, "rx 7900") ||
      contains_icase(r, "rx 7800") ||
      contains_icase(r, "rx 7700") ||
      contains_icase(r, "rx 6") ||
      contains_icase(r, "radeon rx") ||
      contains_icase(r, "geforce") ||
      contains_icase(r, "rtx") ||
      contains_icase(r, "gtx") ||
      contains_icase(r, "quadro") ||
      contains_icase(r, "arc ")) {
    return 1;
  }
  return 0;
}

static int score_renderer(const char *r) {
  if (is_software_renderer(r)) return 10;
  if (contains_icase(r, "7900 xtx")) return 120;
  if (contains_icase(r, "7900 xt")) return 110;
  if (is_discrete_renderer(r)) return 100;
  return 50; /* Integrated physical GPU (e.g. Raphael / Intel UHD) */
}

static void extract_driver(char *dst, size_t cap, const char *gl_ver) {
  if (!gl_ver) {
    copy_str(dst, cap, "unknown");
    return;
  }
  const char *mesa = strstr(gl_ver, "Mesa");
  if (mesa) {
    copy_str(dst, cap, mesa);
    return;
  }
  const char *nv = strstr(gl_ver, "NVIDIA");
  if (nv) {
    copy_str(dst, cap, nv);
    return;
  }
  copy_str(dst, cap, gl_ver);
}

typedef struct {
  EGLDisplay dpy;
  EGLContext ctx;
  EGLSurface surf;
  int initialized;
} RawEgl;

static void close_raw_egl(RawEgl *e, AnimSessionLedger *ledger) {
  if (!e) return;
  if (e->dpy != EGL_NO_DISPLAY && e->initialized) {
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
  if (e->dpy != EGL_NO_DISPLAY && e->initialized) {
    eglTerminate(e->dpy);
    if (ledger) ledger->displays_destroyed++;
    e->initialized = 0;
  }
  e->dpy = EGL_NO_DISPLAY;
}

static void fill_device_info(const char *platform, int32_t dev_idx, int32_t cand_cnt,
                             AnimSessionDeviceInfo *info) {
  memset(info, 0, sizeof(*info));
  copy_str(info->platform, sizeof(info->platform), platform);
  info->device_index = dev_idx;
  info->candidate_count = cand_cnt;

  const char *v = (const char *)glGetString(GL_VENDOR);
  const char *r = (const char *)glGetString(GL_RENDERER);
  const char *gv = (const char *)glGetString(GL_VERSION);
  const char *sv = (const char *)glGetString(GL_SHADING_LANGUAGE_VERSION);

  copy_str(info->vendor, sizeof(info->vendor), v ? v : "");
  copy_str(info->renderer, sizeof(info->renderer), r ? r : "");
  copy_str(info->gl_version, sizeof(info->gl_version), gv ? gv : "");
  copy_str(info->glsl_version, sizeof(info->glsl_version), sv ? sv : "");
  extract_driver(info->driver, sizeof(info->driver), gv);

  GLint maj = 0, min = 0;
  glGetIntegerv(GL_MAJOR_VERSION, &maj);
  glGetIntegerv(GL_MINOR_VERSION, &min);
  info->gl_major = (int32_t)maj;
  info->gl_minor = (int32_t)min;
  info->is_software = is_software_renderer(info->renderer);
  info->is_discrete = is_discrete_renderer(info->renderer);

  GLint iv = 0;
  glGetIntegeri_v(GL_MAX_COMPUTE_WORK_GROUP_COUNT, 0, &iv);
  info->max_wg_count_x = (int32_t)iv;
  iv = 0;
  glGetIntegeri_v(GL_MAX_COMPUTE_WORK_GROUP_COUNT, 1, &iv);
  info->max_wg_count_y = (int32_t)iv;
  iv = 0;
  glGetIntegerv(GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS, &iv);
  info->max_wg_invocations = (int32_t)iv;
  GLint64 iv64 = 0;
  glGetInteger64v(GL_MAX_SHADER_STORAGE_BLOCK_SIZE, &iv64);
  info->max_ssbo_block_size = (int64_t)iv64;

  while (glGetError() != GL_NO_ERROR) {}
}

static int open_display(EGLDisplay dpy, const char *platform, int32_t dev_idx, int32_t cand_cnt,
                        RawEgl *out_egl, AnimSessionDeviceInfo *out_info,
                        AnimSessionLedger *ledger, char *err_buf, int32_t err_buf_cap) {
  RawEgl e = { dpy, EGL_NO_CONTEXT, EGL_NO_SURFACE, 0 };
  if (dpy == EGL_NO_DISPLAY) {
    set_err(err_buf, err_buf_cap, "EGL_NO_DISPLAY");
    return 0;
  }

  EGLint emaj = 0, emin = 0;
  if (!eglInitialize(dpy, &emaj, &emin)) {
    snprintf(err_buf, (size_t)err_buf_cap, "eglInitialize failed on %s (0x%x)",
             platform, (unsigned)eglGetError());
    return 0;
  }
  e.initialized = 1;
  if (ledger) ledger->displays_created++;

  if (!eglBindAPI(EGL_OPENGL_API)) {
    snprintf(err_buf, (size_t)err_buf_cap, "eglBindAPI failed on %s (0x%x)",
             platform, (unsigned)eglGetError());
    close_raw_egl(&e, ledger);
    return 0;
  }

  EGLConfig cfg = NULL;
  EGLint count = 0;
  EGLint attrs_pbuf[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_NONE };
  EGLint attrs_any[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_NONE };
  if (!eglChooseConfig(dpy, attrs_pbuf, &cfg, 1, &count) || count < 1) {
    count = 0;
    if (!eglChooseConfig(dpy, attrs_any, &cfg, 1, &count) || count < 1) {
      snprintf(err_buf, (size_t)err_buf_cap, "eglChooseConfig failed on %s (0x%x)",
               platform, (unsigned)eglGetError());
      close_raw_egl(&e, ledger);
      return 0;
    }
  }

  EGLint ctx_core[] = {
    EGL_CONTEXT_MAJOR_VERSION, 4,
    EGL_CONTEXT_MINOR_VERSION, 3,
    EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
    EGL_NONE
  };
  EGLint ctx_plain[] = {
    EGL_CONTEXT_MAJOR_VERSION, 4,
    EGL_CONTEXT_MINOR_VERSION, 3,
    EGL_NONE
  };
  e.ctx = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, ctx_core);
  if (e.ctx == EGL_NO_CONTEXT) {
    e.ctx = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, ctx_plain);
  }
  if (e.ctx == EGL_NO_CONTEXT) {
    snprintf(err_buf, (size_t)err_buf_cap, "eglCreateContext(4.3) failed on %s (0x%x)",
             platform, (unsigned)eglGetError());
    close_raw_egl(&e, ledger);
    return 0;
  }
  if (ledger) ledger->contexts_created++;

  if (!eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, e.ctx)) {
    EGLint pbuf[] = { EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE };
    e.surf = eglCreatePbufferSurface(dpy, cfg, pbuf);
    if (e.surf == EGL_NO_SURFACE) {
      snprintf(err_buf, (size_t)err_buf_cap, "eglMakeCurrent & pbuffer fallback failed on %s", platform);
      close_raw_egl(&e, ledger);
      return 0;
    }
    if (ledger) ledger->surfaces_created++;
    if (!eglMakeCurrent(dpy, e.surf, e.surf, e.ctx)) {
      snprintf(err_buf, (size_t)err_buf_cap, "eglMakeCurrent(pbuffer) failed on %s", platform);
      close_raw_egl(&e, ledger);
      return 0;
    }
  }

  AnimSessionDeviceInfo info;
  fill_device_info(platform, dev_idx, cand_cnt, &info);
  if (info.gl_major < 4 || (info.gl_major == 4 && info.gl_minor < 3)) {
    snprintf(err_buf, (size_t)err_buf_cap, "GL %d.%d < 4.3 on %s",
             info.gl_major, info.gl_minor, info.renderer);
    close_raw_egl(&e, ledger);
    return 0;
  }

  *out_egl = e;
  *out_info = info;
  return 1;
}

static int ensure_current(AnimGpuSession *sess) {
  if (!sess || !sess->active || sess->context_lost) return 0;
  EGLDisplay dpy = (EGLDisplay)sess->display;
  EGLContext ctx = (EGLContext)sess->context;
  EGLSurface surf = (EGLSurface)sess->surface;
  if (eglGetCurrentContext() == ctx) return 1;
  return eglMakeCurrent(dpy, surf, surf, ctx) ? 1 : 0;
}

static void destroy_gl_objects_only(AnimGpuSession *sess, AnimSessionLedger *ledger) {
  if (!sess || !sess->active) return;

  EGLDisplay dpy = (EGLDisplay)sess->display;
  EGLContext ctx = (EGLContext)sess->context;
  EGLSurface surf = (EGLSurface)sess->surface;
  if (dpy != EGL_NO_DISPLAY && ctx != EGL_NO_CONTEXT) {
    eglMakeCurrent(dpy, surf, surf, ctx);
  }

  for (int i = 0; i < ANIM_GPU_MAX_PROGRAM_SLOTS; i++) {
    if (sess->programs[i].occupied) {
      if (sess->programs[i].gl_program != 0) {
        glDeleteProgram(sess->programs[i].gl_program);
        if (ledger) ledger->programs_destroyed++;
        sess->programs[i].gl_program = 0;
      }
      sess->programs[i].occupied = 0;
      sess->programs[i].generation++;
    }
  }

  uint32_t *buf_ptrs[5] = {
    &sess->ubo_camera, &sess->ssbo_boxes,
    &sess->ssbo_rgba, &sess->ssbo_depth, &sess->ssbo_labels
  };
  for (int i = 0; i < 5; i++) {
    if (*(buf_ptrs[i]) != 0) {
      GLuint b = (GLuint)(*(buf_ptrs[i]));
      glDeleteBuffers(1, &b);
      if (ledger) ledger->buffers_destroyed++;
      *(buf_ptrs[i]) = 0;
    }
  }
  sess->ssbo_boxes_capacity = 0;
  sess->frame_width = 0;
  sess->frame_height = 0;

  if (sess->timer_query != 0) {
    GLuint q = (GLuint)sess->timer_query;
    glDeleteQueries(1, &q);
    if (ledger) ledger->queries_destroyed++;
    sess->timer_query = 0;
  }

  RawEgl e;
  e.dpy = dpy;
  e.ctx = ctx;
  e.surf = surf;
  e.initialized = (dpy != EGL_NO_DISPLAY) ? 1 : 0;
  close_raw_egl(&e, ledger);

  sess->display = NULL;
  sess->context = NULL;
  sess->surface = NULL;
  sess->active = 0;
}

int32_t anim_gpu_enumerate_devices(AnimSessionDeviceInfo *out_devices,
                                   int32_t max_devices,
                                   AnimSessionLedger *ledger) {
  if (!out_devices || max_devices <= 0) return 0;

  PFNEGLQUERYDEVICESEXTPROC pQueryDevices =
      (PFNEGLQUERYDEVICESEXTPROC)eglGetProcAddress("eglQueryDevicesEXT");
  PFNEGLGETPLATFORMDISPLAYEXTPROC pGetPlatformDisplay =
      (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");

  int32_t written = 0;
  if (pQueryDevices && pGetPlatformDisplay) {
    EGLDeviceEXT devs[16];
    EGLint num_devs = 0;
    if (pQueryDevices(16, devs, &num_devs) && num_devs > 0) {
      for (EGLint i = 0; i < num_devs && written < max_devices; i++) {
        EGLDisplay dpy = pGetPlatformDisplay(EGL_PLATFORM_DEVICE_EXT, devs[i], NULL);
        RawEgl probe_egl;
        AnimSessionDeviceInfo probe_info;
        char probe_err[256] = {0};
        if (open_display(dpy, "egl-device", (int32_t)i, (int32_t)num_devs,
                         &probe_egl, &probe_info, ledger, probe_err, (int32_t)sizeof(probe_err))) {
          out_devices[written++] = probe_info;
          close_raw_egl(&probe_egl, ledger);
        }
      }
    }
  }
  return written;
}

AnimSessionStatus anim_gpu_session_init(AnimGpuSession *sess,
                                        int32_t prefer_hardware,
                                        AnimSessionLedger *ledger,
                                        char *err_buf,
                                        int32_t err_buf_cap) {
  set_err(err_buf, err_buf_cap, "");
  if (!sess) {
    set_err(err_buf, err_buf_cap, "null session pointer");
    return ANIM_SESSION_ERR_INVALID;
  }

  /* Preserve program slot generations across rebuilds so pre-loss handles remain stale! */
  uint32_t saved_gens[ANIM_GPU_MAX_PROGRAM_SLOTS];
  uint32_t prev_ctx_gen = sess->context_generation;
  for (int i = 0; i < ANIM_GPU_MAX_PROGRAM_SLOTS; i++) {
    saved_gens[i] = sess->programs[i].generation;
    if (saved_gens[i] == 0) saved_gens[i] = 1;
  }
  if (sess->active) {
    destroy_gl_objects_only(sess, ledger);
  }
  memset(sess, 0, sizeof(*sess));
  sess->context_generation = prev_ctx_gen + 1;
  sess->prefer_hardware = prefer_hardware;
  for (int i = 0; i < ANIM_GPU_MAX_PROGRAM_SLOTS; i++) {
    sess->programs[i].generation = saved_gens[i];
  }

  const char *force_sw = getenv("LIBGL_ALWAYS_SOFTWARE");
  int env_force_sw = (force_sw != NULL && strcmp(force_sw, "1") == 0);

  PFNEGLQUERYDEVICESEXTPROC pQueryDevices =
      (PFNEGLQUERYDEVICESEXTPROC)eglGetProcAddress("eglQueryDevicesEXT");
  PFNEGLQUERYDEVICESTRINGEXTPROC pQueryDevStr =
      (PFNEGLQUERYDEVICESTRINGEXTPROC)eglGetProcAddress("eglQueryDeviceStringEXT");
  PFNEGLGETPLATFORMDISPLAYEXTPROC pGetPlatformDisplay =
      (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");

  RawEgl chosen = { EGL_NO_DISPLAY, EGL_NO_CONTEXT, EGL_NO_SURFACE, 0 };
  AnimSessionDeviceInfo chosen_info;
  memset(&chosen_info, 0, sizeof(chosen_info));
  int found = 0;

  if (prefer_hardware && !env_force_sw && pQueryDevices && pGetPlatformDisplay) {
    EGLDeviceEXT devs[16];
    EGLint num_devs = 0;
    if (pQueryDevices(16, devs, &num_devs) && num_devs > 0) {
      int best_idx = -1;
      int best_score = -1;
      /* Probe all non-software EGL devices and pick the highest-scoring GPU
       * (e.g., discrete AMD Navi 31 RX 7900 over integrated Raphael!). */
      for (EGLint i = 0; i < num_devs; i++) {
        const char *dexts = pQueryDevStr ? pQueryDevStr(devs[i], EGL_EXTENSIONS) : NULL;
        if (dexts && strstr(dexts, "EGL_MESA_device_software") != NULL) {
          continue;
        }
        EGLDisplay dpy = pGetPlatformDisplay(EGL_PLATFORM_DEVICE_EXT, devs[i], NULL);
        RawEgl probe_egl;
        AnimSessionDeviceInfo probe_info;
        char probe_err[256] = {0};
        if (open_display(dpy, "egl-device-hw", (int32_t)i, (int32_t)num_devs,
                         &probe_egl, &probe_info, ledger, probe_err, (int32_t)sizeof(probe_err))) {
          int sc = score_renderer(probe_info.renderer);
          close_raw_egl(&probe_egl, ledger);
          if (!probe_info.is_software && sc > best_score) {
            best_score = sc;
            best_idx = (int)i;
          }
        }
      }
      if (best_idx >= 0) {
        EGLDisplay dpy = pGetPlatformDisplay(EGL_PLATFORM_DEVICE_EXT, devs[best_idx], NULL);
        if (open_display(dpy, "egl-device-hw", (int32_t)best_idx, (int32_t)num_devs,
                         &chosen, &chosen_info, ledger, err_buf, err_buf_cap)) {
          found = 1;
        }
      }
    }
  }

  if (!found && pGetPlatformDisplay) {
    EGLDisplay dpy = pGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    if (open_display(dpy, "egl-surfaceless", 0, 1, &chosen, &chosen_info, ledger, err_buf, err_buf_cap)) {
      found = 1;
    }
  }

  if (!found) {
    EGLDisplay dpy = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (open_display(dpy, "egl-default", 0, 1, &chosen, &chosen_info, ledger, err_buf, err_buf_cap)) {
      found = 1;
    }
  }

  if (!found) {
    return ANIM_SESSION_ERR_CONTEXT;
  }

  /* Allocate persistent camera UBO, boxes SSBO, and GL_TIME_ELAPSED timer query. */
  GLuint init_bufs[2] = { 0, 0 };
  glGenBuffers(2, init_bufs);
  for (int i = 0; i < 2; i++) {
    if (init_bufs[i] != 0 && ledger) ledger->buffers_created++;
  }
  GLuint tq = 0;
  glGenQueries(1, &tq);
  if (tq != 0 && ledger) ledger->queries_created++;

  if (init_bufs[0] == 0 || init_bufs[1] == 0 || tq == 0) {
    for (int i = 0; i < 2; i++) {
      if (init_bufs[i] != 0) {
        glDeleteBuffers(1, &init_bufs[i]);
        if (ledger) ledger->buffers_destroyed++;
      }
    }
    if (tq != 0) {
      glDeleteQueries(1, &tq);
      if (ledger) ledger->queries_destroyed++;
    }
    close_raw_egl(&chosen, ledger);
    set_err(err_buf, err_buf_cap, "Failed to create persistent UBO/SSBO/timer query");
    return ANIM_SESSION_ERR_GL;
  }

  /* Pre-allocate 192-byte camera UBO (12 x vec4). */
  glBindBuffer(GL_UNIFORM_BUFFER, init_bufs[0]);
  glBufferData(GL_UNIFORM_BUFFER, 192, NULL, GL_DYNAMIC_DRAW);
  glBindBuffer(GL_UNIFORM_BUFFER, 0);

  sess->display = (void *)chosen.dpy;
  sess->context = (void *)chosen.ctx;
  sess->surface = (void *)chosen.surf;
  sess->ubo_camera = (uint32_t)init_bufs[0];
  sess->ssbo_boxes = (uint32_t)init_bufs[1];
  sess->ssbo_boxes_capacity = 0;
  sess->timer_query = (uint32_t)tq;
  sess->info = chosen_info;
  sess->active = 1;
  sess->context_lost = 0;
  return ANIM_SESSION_OK;
}

void anim_gpu_session_destroy(AnimGpuSession *sess, AnimSessionLedger *ledger) {
  if (!sess) return;
  destroy_gl_objects_only(sess, ledger);
  sess->context_lost = 0;
}

void anim_gpu_session_invalidate(AnimGpuSession *sess, AnimSessionLedger *ledger) {
  if (!sess) return;
  destroy_gl_objects_only(sess, ledger);
  /* Bump all generations so every previously issued HandleId is permanently stale. */
  for (int i = 0; i < ANIM_GPU_MAX_PROGRAM_SLOTS; i++) {
    sess->programs[i].generation++;
    sess->programs[i].occupied = 0;
    sess->programs[i].gl_program = 0;
  }
  sess->context_lost = 1;
}

AnimSessionStatus anim_gpu_session_create_program(AnimGpuSession *sess,
                                                  const char *glsl_src,
                                                  uint32_t *out_slot,
                                                  uint32_t *out_gen,
                                                  AnimSessionLedger *ledger,
                                                  char *err_buf,
                                                  int32_t err_buf_cap) {
  set_err(err_buf, err_buf_cap, "");
  if (!sess || !glsl_src || !out_slot || !out_gen) {
    set_err(err_buf, err_buf_cap, "invalid arguments to create_program");
    return ANIM_SESSION_ERR_INVALID;
  }
  if (sess->context_lost || !sess->active) {
    set_err(err_buf, err_buf_cap, "GPU session context is lost or inactive");
    return ANIM_SESSION_ERR_LOST;
  }
  if (!ensure_current(sess)) {
    set_err(err_buf, err_buf_cap, "eglMakeCurrent failed on persistent session");
    return ANIM_SESSION_ERR_CONTEXT;
  }

  int free_slot = -1;
  for (int i = 0; i < ANIM_GPU_MAX_PROGRAM_SLOTS; i++) {
    if (!sess->programs[i].occupied) {
      free_slot = i;
      break;
    }
  }
  if (free_slot < 0) {
    set_err(err_buf, err_buf_cap, "Program slot table full (max 16 programs)");
    return ANIM_SESSION_ERR_CAPACITY;
  }

  GLuint sh = glCreateShader(GL_COMPUTE_SHADER);
  if (sh == 0) {
    set_err(err_buf, err_buf_cap, "glCreateShader failed");
    return ANIM_SESSION_ERR_GL;
  }
  if (ledger) ledger->shaders_created++;

  glShaderSource(sh, 1, &glsl_src, NULL);
  glCompileShader(sh);

  GLint ok = 0;
  glGetShaderiv(sh, GL_COMPILE_STATUS, &ok);
  if (!ok) {
    GLsizei written = 0;
    glGetShaderInfoLog(sh, err_buf_cap - 1, &written, err_buf);
    err_buf[written < err_buf_cap ? written : err_buf_cap - 1] = '\0';
    glDeleteShader(sh);
    if (ledger) ledger->shaders_destroyed++;
    return ANIM_SESSION_ERR_COMPILE;
  }

  GLuint prog = glCreateProgram();
  if (prog == 0) {
    glDeleteShader(sh);
    if (ledger) ledger->shaders_destroyed++;
    set_err(err_buf, err_buf_cap, "glCreateProgram failed");
    return ANIM_SESSION_ERR_GL;
  }
  if (ledger) ledger->programs_created++;

  glAttachShader(prog, sh);
  glLinkProgram(prog);
  /* Detach & delete shader object immediately after link (program retains binary). */
  glDetachShader(prog, sh);
  glDeleteShader(sh);
  if (ledger) ledger->shaders_destroyed++;

  ok = 0;
  glGetProgramiv(prog, GL_LINK_STATUS, &ok);
  if (!ok) {
    GLsizei written = 0;
    glGetProgramInfoLog(prog, err_buf_cap - 1, &written, err_buf);
    err_buf[written < err_buf_cap ? written : err_buf_cap - 1] = '\0';
    glDeleteProgram(prog);
    if (ledger) ledger->programs_destroyed++;
    return ANIM_SESSION_ERR_LINK;
  }

  sess->programs[free_slot].gl_program = (uint32_t)prog;
  sess->programs[free_slot].occupied = 1;
  sess->programs[free_slot].generation++;
  *out_slot = (uint32_t)free_slot;
  *out_gen = sess->programs[free_slot].generation;
  return ANIM_SESSION_OK;
}

AnimSessionStatus anim_gpu_session_release_program(AnimGpuSession *sess,
                                                   uint32_t slot,
                                                   uint32_t gen,
                                                   AnimSessionLedger *ledger) {
  if (!sess || sess->context_lost || !sess->active) {
    return ANIM_SESSION_ERR_LOST;
  }
  if (slot >= ANIM_GPU_MAX_PROGRAM_SLOTS ||
      !sess->programs[slot].occupied ||
      sess->programs[slot].generation != gen) {
    return ANIM_SESSION_ERR_STALE_HANDLE;
  }
  ensure_current(sess);
  if (sess->programs[slot].gl_program != 0) {
    glDeleteProgram(sess->programs[slot].gl_program);
    if (ledger) ledger->programs_destroyed++;
    sess->programs[slot].gl_program = 0;
  }
  sess->programs[slot].occupied = 0;
  sess->programs[slot].generation++;
  return ANIM_SESSION_OK;
}

int32_t anim_gpu_session_is_program_valid(const AnimGpuSession *sess,
                                          uint32_t slot,
                                          uint32_t gen) {
  if (!sess || !sess->active || sess->context_lost) return 0;
  if (slot >= ANIM_GPU_MAX_PROGRAM_SLOTS) return 0;
  if (!sess->programs[slot].occupied) return 0;
  return (sess->programs[slot].generation == gen) ? 1 : 0;
}

AnimSessionStatus anim_gpu_session_render_frame(AnimGpuSession *sess,
                                                uint32_t prog_slot,
                                                uint32_t prog_gen,
                                                const float *camera_ubo_floats,
                                                const float *boxes_ssbo_floats,
                                                int32_t box_count,
                                                int32_t width,
                                                int32_t height,
                                                float *out_rgba,
                                                float *out_depth,
                                                uint32_t *out_labels,
                                                AnimGpuFrameTiming *out_timing,
                                                AnimSessionLedger *ledger,
                                                char *err_buf,
                                                int32_t err_buf_cap) {
  set_err(err_buf, err_buf_cap, "");
  if (out_timing) memset(out_timing, 0, sizeof(*out_timing));

  if (!sess) {
    set_err(err_buf, err_buf_cap, "null session");
    return ANIM_SESSION_ERR_INVALID;
  }
  if (sess->context_lost || !sess->active) {
    set_err(err_buf, err_buf_cap, "GPU context lost or inactive; rebuild session from immutable CPU state");
    return ANIM_SESSION_ERR_LOST;
  }
  if (!anim_gpu_session_is_program_valid(sess, prog_slot, prog_gen)) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "Stale or invalid GPU program handle (slot=%u, gen=%u)",
             (unsigned)prog_slot, (unsigned)prog_gen);
    return ANIM_SESSION_ERR_STALE_HANDLE;
  }
  if (width <= 0 || height <= 0 || !camera_ubo_floats || !out_rgba || !out_depth || !out_labels) {
    set_err(err_buf, err_buf_cap, "invalid render_frame dimensions or buffers");
    return ANIM_SESSION_ERR_INVALID;
  }

  const int64_t pixels = (int64_t)width * (int64_t)height;
  const int64_t rgba_bytes = pixels * 16;
  const int64_t depth_bytes = pixels * 4;
  const int64_t label_bytes = pixels * 4;
  const int32_t wg_x = (width + 15) / 16;
  const int32_t wg_y = (height + 15) / 16;

  if (wg_x > sess->info.max_wg_count_x || wg_y > sess->info.max_wg_count_y ||
      rgba_bytes > sess->info.max_ssbo_block_size) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "Frame %dx%d exceeds device workgroup/SSBO limits", width, height);
    return ANIM_SESSION_ERR_CAPACITY;
  }

  if (!ensure_current(sess)) {
    set_err(err_buf, err_buf_cap, "eglMakeCurrent failed");
    return ANIM_SESSION_ERR_CONTEXT;
  }

  const double t_total_start = now_ms();
  const double t_upload_start = t_total_start;

  /* 1. Upload camera + indicator UBO (192 bytes, binding 0). */
  glBindBuffer(GL_UNIFORM_BUFFER, (GLuint)sess->ubo_camera);
  glBufferSubData(GL_UNIFORM_BUFFER, 0, 192, camera_ubo_floats);
  glBindBufferBase(GL_UNIFORM_BUFFER, 0, (GLuint)sess->ubo_camera);

  /* 2. Upload boxes SSBO (96 bytes/box, binding 1), growing capacity only when needed. */
  const int32_t eff_boxes = (box_count > 0) ? box_count : 1;
  const GLsizeiptr boxes_bytes = (GLsizeiptr)eff_boxes * 96;
  glBindBuffer(GL_SHADER_STORAGE_BUFFER, (GLuint)sess->ssbo_boxes);
  if (eff_boxes > sess->ssbo_boxes_capacity) {
    int32_t new_cap = eff_boxes < 64 ? 64 : eff_boxes;
    glBufferData(GL_SHADER_STORAGE_BUFFER, (GLsizeiptr)new_cap * 96, NULL, GL_DYNAMIC_DRAW);
    sess->ssbo_boxes_capacity = new_cap;
  }
  if (box_count > 0 && boxes_ssbo_floats) {
    glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, boxes_bytes, boxes_ssbo_floats);
  }
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, (GLuint)sess->ssbo_boxes);

  /* 3. Ensure persistent output SSBOs match (width, height), using GL_STREAM_READ
   *    for fast host-cached readback on AMD radeonsi / Mesa. */
  if (sess->ssbo_rgba == 0 || sess->frame_width != width || sess->frame_height != height) {
    if (sess->ssbo_rgba == 0) {
      GLuint out_bufs[3] = { 0, 0, 0 };
      glGenBuffers(3, out_bufs);
      for (int i = 0; i < 3; i++) {
        if (out_bufs[i] != 0 && ledger) ledger->buffers_created++;
      }
      if (out_bufs[0] == 0 || out_bufs[1] == 0 || out_bufs[2] == 0) {
        set_err(err_buf, err_buf_cap, "glGenBuffers(3) failed for output SSBOs");
        return ANIM_SESSION_ERR_GL;
      }
      sess->ssbo_rgba = (uint32_t)out_bufs[0];
      sess->ssbo_depth = (uint32_t)out_bufs[1];
      sess->ssbo_labels = (uint32_t)out_bufs[2];
    }
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, (GLuint)sess->ssbo_rgba);
    glBufferData(GL_SHADER_STORAGE_BUFFER, (GLsizeiptr)rgba_bytes, NULL, GL_STREAM_READ);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, (GLuint)sess->ssbo_depth);
    glBufferData(GL_SHADER_STORAGE_BUFFER, (GLsizeiptr)depth_bytes, NULL, GL_STREAM_READ);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, (GLuint)sess->ssbo_labels);
    glBufferData(GL_SHADER_STORAGE_BUFFER, (GLsizeiptr)label_bytes, NULL, GL_STREAM_READ);
    sess->frame_width = width;
    sess->frame_height = height;
  }

  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 2, (GLuint)sess->ssbo_rgba);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 3, (GLuint)sess->ssbo_depth);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 4, (GLuint)sess->ssbo_labels);

  const double t_upload_end = now_ms();

  /* 4. Dispatch 2D compute shader (16x16 workgroups) timed with GL_TIME_ELAPSED! */
  glUseProgram((GLuint)sess->programs[prog_slot].gl_program);
  glBeginQuery(GL_TIME_ELAPSED, (GLuint)sess->timer_query);
  glDispatchCompute((GLuint)wg_x, (GLuint)wg_y, 1);
  glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT | GL_CLIENT_MAPPED_BUFFER_BARRIER_BIT);
  glEndQuery(GL_TIME_ELAPSED);

  /* 5. Read back RGBA, depth, and labels into host buffers. */
  const double t_read_start = now_ms();

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, (GLuint)sess->ssbo_rgba);
  void *p_rgba = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)rgba_bytes, GL_MAP_READ_BIT);
  if (p_rgba) {
    memcpy(out_rgba, p_rgba, (size_t)rgba_bytes);
    glUnmapBuffer(GL_SHADER_STORAGE_BUFFER);
  } else {
    glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)rgba_bytes, out_rgba);
  }

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, (GLuint)sess->ssbo_depth);
  void *p_depth = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)depth_bytes, GL_MAP_READ_BIT);
  if (p_depth) {
    memcpy(out_depth, p_depth, (size_t)depth_bytes);
    glUnmapBuffer(GL_SHADER_STORAGE_BUFFER);
  } else {
    glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)depth_bytes, out_depth);
  }

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, (GLuint)sess->ssbo_labels);
  void *p_labels = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)label_bytes, GL_MAP_READ_BIT);
  if (p_labels) {
    memcpy(out_labels, p_labels, (size_t)label_bytes);
    glUnmapBuffer(GL_SHADER_STORAGE_BUFFER);
  } else {
    glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)label_bytes, out_labels);
  }

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, 0);
  glUseProgram(0);

  const double t_read_end = now_ms();

  /* Retrieve GPU device execution time in nanoseconds from GL_TIME_ELAPSED query. */
  GLuint64 gpu_ns = 0;
  glGetQueryObjectui64v((GLuint)sess->timer_query, GL_QUERY_RESULT, &gpu_ns);

  GLenum err = glGetError();
  if (err != GL_NO_ERROR) {
    snprintf(err_buf, (size_t)err_buf_cap, "GL error during GPU preview frame: 0x%x", (unsigned)err);
    return ANIM_SESSION_ERR_GL;
  }

  if (out_timing) {
    out_timing->upload_ms = t_upload_end - t_upload_start;
    out_timing->gpu_exec_ms = (double)gpu_ns / 1.0e6;
    out_timing->readback_ms = t_read_end - t_read_start;
    out_timing->total_ms = t_read_end - t_total_start;
  }
  return ANIM_SESSION_OK;
}
