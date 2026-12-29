#define GL_GLEXT_PROTOTYPES 1
#include "gl_backend.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/glcorearb.h>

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

static int is_software_renderer(const char *renderer) {
  if (!renderer || !*renderer) return 1;
  return contains_icase(renderer, "llvmpipe") ||
         contains_icase(renderer, "softpipe") ||
         contains_icase(renderer, "swrast") ||
         contains_icase(renderer, "swiftshader") ||
         contains_icase(renderer, "lavapipe") ||
         contains_icase(renderer, "software") ||
         contains_icase(renderer, "microsoft basic render");
}

static void extract_driver_string(char *dst, size_t cap,
                                  const char *gl_ver,
                                  const char *egl_vendor) {
  if (gl_ver) {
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
    return;
  }
  copy_str(dst, cap, egl_vendor ? egl_vendor : "unknown");
}

typedef struct {
  EGLDisplay dpy;
  EGLContext ctx;
  EGLSurface surf;
  int initialized;
} EglCtx;

static void close_egl_ctx(EglCtx *c, AnimGlLedger *ledger) {
  if (!c) return;
  if (c->dpy != EGL_NO_DISPLAY && c->initialized) {
    eglMakeCurrent(c->dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
  }
  if (c->surf != EGL_NO_SURFACE && c->dpy != EGL_NO_DISPLAY) {
    eglDestroySurface(c->dpy, c->surf);
    if (ledger) ledger->surfaces_destroyed++;
    c->surf = EGL_NO_SURFACE;
  }
  if (c->ctx != EGL_NO_CONTEXT && c->dpy != EGL_NO_DISPLAY) {
    eglDestroyContext(c->dpy, c->ctx);
    if (ledger) ledger->contexts_destroyed++;
    c->ctx = EGL_NO_CONTEXT;
  }
  if (c->dpy != EGL_NO_DISPLAY && c->initialized) {
    eglTerminate(c->dpy);
    if (ledger) ledger->displays_destroyed++;
    c->initialized = 0;
  }
  c->dpy = EGL_NO_DISPLAY;
}

static void populate_device_info(EGLDisplay dpy, const char *platform_name,
                                 AnimGlDeviceInfo *info) {
  memset(info, 0, sizeof(*info));
  copy_str(info->platform, sizeof(info->platform), platform_name);

  const char *v = (const char *)glGetString(GL_VENDOR);
  const char *r = (const char *)glGetString(GL_RENDERER);
  const char *gv = (const char *)glGetString(GL_VERSION);
  const char *sv = (const char *)glGetString(GL_SHADING_LANGUAGE_VERSION);
  const char *ev = eglQueryString(dpy, EGL_VERSION);
  const char *evend = eglQueryString(dpy, EGL_VENDOR);

  copy_str(info->vendor, sizeof(info->vendor), v ? v : "");
  copy_str(info->renderer, sizeof(info->renderer), r ? r : "");
  copy_str(info->gl_version, sizeof(info->gl_version), gv ? gv : "");
  copy_str(info->glsl_version, sizeof(info->glsl_version), sv ? sv : "");
  copy_str(info->egl_version, sizeof(info->egl_version), ev ? ev : "");
  copy_str(info->egl_vendor, sizeof(info->egl_vendor), evend ? evend : "");
  extract_driver_string(info->driver, sizeof(info->driver), gv, evend);

  GLint maj = 0, min = 0;
  glGetIntegerv(GL_MAJOR_VERSION, &maj);
  glGetIntegerv(GL_MINOR_VERSION, &min);
  info->gl_major = (int32_t)maj;
  info->gl_minor = (int32_t)min;
  info->is_software = is_software_renderer(info->renderer);

  for (GLuint i = 0; i < 3; i++) {
    GLint val = 0;
    glGetIntegeri_v(GL_MAX_COMPUTE_WORK_GROUP_COUNT, i, &val);
    info->max_wg_count[i] = (int32_t)val;
    val = 0;
    glGetIntegeri_v(GL_MAX_COMPUTE_WORK_GROUP_SIZE, i, &val);
    info->max_wg_size[i] = (int32_t)val;
  }

  GLint iv = 0;
  glGetIntegerv(GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS, &iv);
  info->max_wg_invocations = (int32_t)iv;

  iv = 0;
  glGetIntegerv(GL_MAX_SHADER_STORAGE_BUFFER_BINDINGS, &iv);
  info->max_ssbo_bindings = (int32_t)iv;

  GLint64 iv64 = 0;
  glGetInteger64v(GL_MAX_SHADER_STORAGE_BLOCK_SIZE, &iv64);
  info->max_ssbo_block_size = (int64_t)iv64;

  iv = 0;
  glGetIntegerv(GL_MAX_UNIFORM_BLOCK_SIZE, &iv);
  info->max_ubo_block_size = (int32_t)iv;

  iv = 0;
  glGetIntegerv(GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT, &iv);
  info->ubo_offset_alignment = (int32_t)iv;

  iv = 0;
  glGetIntegerv(GL_SHADER_STORAGE_BUFFER_OFFSET_ALIGNMENT, &iv);
  info->ssbo_offset_alignment = (int32_t)iv;

  /* Drain any benign query error so callers start with GL_NO_ERROR. */
  while (glGetError() != GL_NO_ERROR) {}
}

static int try_open_display(EGLDisplay dpy,
                            const char *platform_name,
                            int require_hw,
                            EglCtx *out_ctx,
                            AnimGlDeviceInfo *out_info,
                            AnimGlLedger *ledger,
                            char *err_buf,
                            int32_t err_buf_cap) {
  EglCtx c;
  c.dpy = dpy;
  c.ctx = EGL_NO_CONTEXT;
  c.surf = EGL_NO_SURFACE;
  c.initialized = 0;

  if (dpy == EGL_NO_DISPLAY) {
    set_err(err_buf, err_buf_cap, "eglGetDisplay returned EGL_NO_DISPLAY");
    return 0;
  }

  EGLint egl_maj = 0, egl_min = 0;
  if (!eglInitialize(dpy, &egl_maj, &egl_min)) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "eglInitialize failed on %s (eglError=0x%x)",
             platform_name, (unsigned)eglGetError());
    return 0;
  }
  c.initialized = 1;
  if (ledger) ledger->displays_created++;

  if (!eglBindAPI(EGL_OPENGL_API)) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "eglBindAPI(EGL_OPENGL_API) failed on %s (eglError=0x%x)",
             platform_name, (unsigned)eglGetError());
    close_egl_ctx(&c, ledger);
    return 0;
  }

  EGLConfig config = NULL;
  EGLint count = 0;
  EGLint attrs_pbuf[] = {
    EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
    EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
    EGL_NONE
  };
  EGLint attrs_any[] = {
    EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
    EGL_NONE
  };

  if (!eglChooseConfig(dpy, attrs_pbuf, &config, 1, &count) || count < 1) {
    count = 0;
    if (!eglChooseConfig(dpy, attrs_any, &config, 1, &count) || count < 1) {
      snprintf(err_buf, (size_t)err_buf_cap,
               "eglChooseConfig found no OpenGL config on %s (eglError=0x%x)",
               platform_name, (unsigned)eglGetError());
      close_egl_ctx(&c, ledger);
      return 0;
    }
  }

  EGLint ctx_attrs_core[] = {
    EGL_CONTEXT_MAJOR_VERSION, 4,
    EGL_CONTEXT_MINOR_VERSION, 3,
    EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
    EGL_NONE
  };
  EGLint ctx_attrs_plain[] = {
    EGL_CONTEXT_MAJOR_VERSION, 4,
    EGL_CONTEXT_MINOR_VERSION, 3,
    EGL_NONE
  };

  c.ctx = eglCreateContext(dpy, config, EGL_NO_CONTEXT, ctx_attrs_core);
  if (c.ctx == EGL_NO_CONTEXT) {
    c.ctx = eglCreateContext(dpy, config, EGL_NO_CONTEXT, ctx_attrs_plain);
  }
  if (c.ctx == EGL_NO_CONTEXT) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "eglCreateContext(GL 4.3) failed on %s (eglError=0x%x)",
             platform_name, (unsigned)eglGetError());
    close_egl_ctx(&c, ledger);
    return 0;
  }
  if (ledger) ledger->contexts_created++;

  if (!eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, c.ctx)) {
    EGLint pbuf_attrs[] = { EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE };
    c.surf = eglCreatePbufferSurface(dpy, config, pbuf_attrs);
    if (c.surf == EGL_NO_SURFACE) {
      snprintf(err_buf, (size_t)err_buf_cap,
               "eglMakeCurrent(surfaceless) and pbuffer fallback failed on %s (eglError=0x%x)",
               platform_name, (unsigned)eglGetError());
      close_egl_ctx(&c, ledger);
      return 0;
    }
    if (ledger) ledger->surfaces_created++;
    if (!eglMakeCurrent(dpy, c.surf, c.surf, c.ctx)) {
      snprintf(err_buf, (size_t)err_buf_cap,
               "eglMakeCurrent(pbuffer) failed on %s (eglError=0x%x)",
               platform_name, (unsigned)eglGetError());
      close_egl_ctx(&c, ledger);
      return 0;
    }
  }

  AnimGlDeviceInfo info;
  populate_device_info(dpy, platform_name, &info);

  if (info.gl_major < 4 || (info.gl_major == 4 && info.gl_minor < 3)) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "OpenGL %d.%d on %s (%s) is below required 4.3 compute minimum",
             info.gl_major, info.gl_minor, info.renderer, platform_name);
    close_egl_ctx(&c, ledger);
    return 0;
  }

  if (require_hw && info.is_software) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "Skipping software renderer '%s' while probing for physical hardware",
             info.renderer);
    close_egl_ctx(&c, ledger);
    return 0;
  }

  *out_ctx = c;
  if (out_info) *out_info = info;
  return 1;
}

static int open_egl_context(int32_t prefer_hardware,
                            EglCtx *out_ctx,
                            AnimGlDeviceInfo *out_info,
                            AnimGlLedger *ledger,
                            char *err_buf,
                            int32_t err_buf_cap) {
  const char *force_sw = getenv("LIBGL_ALWAYS_SOFTWARE");
  int env_force_sw = (force_sw != NULL && strcmp(force_sw, "1") == 0);

  PFNEGLQUERYDEVICESEXTPROC pQueryDevices =
      (PFNEGLQUERYDEVICESEXTPROC)eglGetProcAddress("eglQueryDevicesEXT");
  PFNEGLQUERYDEVICESTRINGEXTPROC pQueryDevStr =
      (PFNEGLQUERYDEVICESTRINGEXTPROC)eglGetProcAddress("eglQueryDeviceStringEXT");
  PFNEGLGETPLATFORMDISPLAYEXTPROC pGetPlatformDisplay =
      (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");

  if (prefer_hardware && !env_force_sw) {
    /* Pass 1: Look specifically for physical hardware EGL devices first. */
    if (pQueryDevices && pGetPlatformDisplay) {
      EGLDeviceEXT devs[16];
      EGLint num_devs = 0;
      if (pQueryDevices(16, devs, &num_devs) && num_devs > 0) {
        for (EGLint i = 0; i < num_devs; i++) {
          const char *dexts = pQueryDevStr ? pQueryDevStr(devs[i], EGL_EXTENSIONS) : NULL;
          if (dexts && strstr(dexts, "EGL_MESA_device_software") != NULL) {
            continue;
          }
          EGLDisplay dpy = pGetPlatformDisplay(EGL_PLATFORM_DEVICE_EXT, devs[i], NULL);
          if (try_open_display(dpy, "egl-device-hw", 1, out_ctx, out_info, ledger, err_buf, err_buf_cap)) {
            return 1;
          }
        }
      }
    }

    /* Pass 2: Try surfaceless / default display requiring hardware. */
    if (pGetPlatformDisplay) {
      EGLDisplay dpy = pGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
      if (try_open_display(dpy, "egl-surfaceless", 1, out_ctx, out_info, ledger, err_buf, err_buf_cap)) {
        return 1;
      }
    }
    {
      EGLDisplay dpy = eglGetDisplay(EGL_DEFAULT_DISPLAY);
      if (try_open_display(dpy, "egl-default", 1, out_ctx, out_info, ledger, err_buf, err_buf_cap)) {
        return 1;
      }
    }
    /* No hardware device succeeded; fall through to allow software reporting
     * (caller inspects out_info->is_software so hardware is never falsely claimed). */
  }

  /* Surfaceless Mesa works headlessly without requiring X11/Wayland DISPLAY. */
  if (pGetPlatformDisplay) {
    EGLDisplay dpy = pGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    if (try_open_display(dpy, "egl-surfaceless", 0, out_ctx, out_info, ledger, err_buf, err_buf_cap)) {
      return 1;
    }
  }

  /* Default display fallback. */
  {
    EGLDisplay dpy = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (try_open_display(dpy, "egl-default", 0, out_ctx, out_info, ledger, err_buf, err_buf_cap)) {
      return 1;
    }
  }

  /* Enumerated EGL devices fallback (including software device). */
  if (pQueryDevices && pGetPlatformDisplay) {
    EGLDeviceEXT devs[16];
    EGLint num_devs = 0;
    if (pQueryDevices(16, devs, &num_devs) && num_devs > 0) {
      for (EGLint i = 0; i < num_devs; i++) {
        EGLDisplay dpy = pGetPlatformDisplay(EGL_PLATFORM_DEVICE_EXT, devs[i], NULL);
        if (try_open_display(dpy, "egl-device", 0, out_ctx, out_info, ledger, err_buf, err_buf_cap)) {
          return 1;
        }
      }
    }
  }

  return 0;
}

static AnimGlStatus compile_compute_program(const char *glsl_src,
                                            GLuint *out_shader,
                                            GLuint *out_program,
                                            AnimGlLedger *ledger,
                                            char *err_buf,
                                            int32_t err_buf_cap) {
  *out_shader = 0;
  *out_program = 0;

  GLuint sh = glCreateShader(GL_COMPUTE_SHADER);
  if (sh == 0) {
    snprintf(err_buf, (size_t)err_buf_cap, "glCreateShader(GL_COMPUTE_SHADER) failed (glError=0x%x)", (unsigned)glGetError());
    return ANIM_GL_ERR_GL;
  }
  if (ledger) ledger->shaders_created++;
  *out_shader = sh;

  glShaderSource(sh, 1, &glsl_src, NULL);
  glCompileShader(sh);

  GLint ok = 0;
  glGetShaderiv(sh, GL_COMPILE_STATUS, &ok);
  if (!ok) {
    GLint log_len = 0;
    glGetShaderiv(sh, GL_INFO_LOG_LENGTH, &log_len);
    if (log_len > 0 && err_buf && err_buf_cap > 0) {
      GLsizei written = 0;
      glGetShaderInfoLog(sh, err_buf_cap - 1, &written, err_buf);
      err_buf[written < err_buf_cap ? written : err_buf_cap - 1] = '\0';
    } else {
      set_err(err_buf, err_buf_cap, "GLSL compute shader compilation failed with empty log");
    }
    return ANIM_GL_ERR_COMPILE;
  }

  GLuint prog = glCreateProgram();
  if (prog == 0) {
    snprintf(err_buf, (size_t)err_buf_cap, "glCreateProgram failed (glError=0x%x)", (unsigned)glGetError());
    return ANIM_GL_ERR_GL;
  }
  if (ledger) ledger->programs_created++;
  *out_program = prog;

  glAttachShader(prog, sh);
  glLinkProgram(prog);

  ok = 0;
  glGetProgramiv(prog, GL_LINK_STATUS, &ok);
  if (!ok) {
    GLint log_len = 0;
    glGetProgramiv(prog, GL_INFO_LOG_LENGTH, &log_len);
    if (log_len > 0 && err_buf && err_buf_cap > 0) {
      GLsizei written = 0;
      glGetProgramInfoLog(prog, err_buf_cap - 1, &written, err_buf);
      err_buf[written < err_buf_cap ? written : err_buf_cap - 1] = '\0';
    } else {
      set_err(err_buf, err_buf_cap, "GLSL compute program link failed with empty log");
    }
    return ANIM_GL_ERR_LINK;
  }

  return ANIM_GL_OK;
}

AnimGlStatus anim_gl_probe(int32_t prefer_hardware,
                           AnimGlDeviceInfo *out_info,
                           AnimGlLedger *ledger,
                           char *err_buf,
                           int32_t err_buf_cap) {
  if (out_info) memset(out_info, 0, sizeof(*out_info));
  set_err(err_buf, err_buf_cap, "");

  EglCtx ctx;
  ctx.dpy = EGL_NO_DISPLAY;
  ctx.ctx = EGL_NO_CONTEXT;
  ctx.surf = EGL_NO_SURFACE;
  ctx.initialized = 0;

  if (!open_egl_context(prefer_hardware, &ctx, out_info, ledger, err_buf, err_buf_cap)) {
    return ANIM_GL_ERR_CONTEXT;
  }

  close_egl_ctx(&ctx, ledger);
  return ANIM_GL_OK;
}

AnimGlStatus anim_gl_dispatch_kernel(const char *glsl_src,
                                     const float *in_samples_vec4,
                                     float *out_values,
                                     float *out_derivs_vec4,
                                     int32_t n,
                                     int32_t prefer_hardware,
                                     int32_t max_wg_count_override,
                                     int64_t max_ssbo_bytes_override,
                                     AnimGlDeviceInfo *out_info,
                                     AnimGlLedger *ledger,
                                     char *err_buf,
                                     int32_t err_buf_cap) {
  set_err(err_buf, err_buf_cap, "");
  if (out_info) memset(out_info, 0, sizeof(*out_info));

  if (!glsl_src || !*glsl_src || n < 0) {
    set_err(err_buf, err_buf_cap, "invalid arguments to anim_gl_dispatch_kernel");
    return ANIM_GL_ERR_INVALID;
  }
  if (n == 0) {
    return ANIM_GL_OK;
  }
  if (!in_samples_vec4 || !out_values || !out_derivs_vec4) {
    set_err(err_buf, err_buf_cap, "null buffer pointer for non-empty dispatch");
    return ANIM_GL_ERR_INVALID;
  }

  EglCtx ctx = { EGL_NO_DISPLAY, EGL_NO_CONTEXT, EGL_NO_SURFACE, 0 };
  AnimGlDeviceInfo info;
  memset(&info, 0, sizeof(info));
  GLuint shader = 0;
  GLuint program = 0;
  GLuint bufs[3] = { 0, 0, 0 };
  int bufs_allocated = 0;
  AnimGlStatus status = ANIM_GL_OK;

  if (!open_egl_context(prefer_hardware, &ctx, &info, ledger, err_buf, err_buf_cap)) {
    return ANIM_GL_ERR_CONTEXT;
  }
  if (out_info) *out_info = info;

  /* Validate workgroup and SSBO limits BEFORE any buffer allocation. */
  const int64_t wg_count = ((int64_t)n + 63) / 64;
  const int64_t in_bytes = (int64_t)n * 16;
  const int64_t val_bytes = (int64_t)n * 4;
  const int64_t deriv_bytes = (int64_t)n * 16;

  int32_t eff_max_wg = info.max_wg_count[0];
  if (max_wg_count_override > 0 && (eff_max_wg <= 0 || max_wg_count_override < eff_max_wg)) {
    eff_max_wg = max_wg_count_override;
  }
  int64_t eff_max_ssbo = info.max_ssbo_block_size;
  if (max_ssbo_bytes_override > 0 && (eff_max_ssbo <= 0 || max_ssbo_bytes_override < eff_max_ssbo)) {
    eff_max_ssbo = max_ssbo_bytes_override;
  }

  if (info.max_wg_size[0] < 64 || info.max_wg_invocations < 64) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "Device workgroup size/invocations limit (%d/%d) below required 64",
             info.max_wg_size[0], info.max_wg_invocations);
    status = ANIM_GL_ERR_CAPACITY;
    goto cleanup;
  }
  if (info.max_ssbo_bindings < 3) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "Device SSBO bindings limit (%d) below required 3",
             info.max_ssbo_bindings);
    status = ANIM_GL_ERR_CAPACITY;
    goto cleanup;
  }
  if (wg_count > (int64_t)eff_max_wg) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "Requested workgroup count %lld exceeds supported limit %d (N=%d)",
             (long long)wg_count, eff_max_wg, n);
    status = ANIM_GL_ERR_CAPACITY;
    goto cleanup;
  }
  if (in_bytes > eff_max_ssbo || val_bytes > eff_max_ssbo || deriv_bytes > eff_max_ssbo) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "Requested SSBO buffer size %lld bytes exceeds supported limit %lld bytes (N=%d)",
             (long long)in_bytes, (long long)eff_max_ssbo, n);
    status = ANIM_GL_ERR_CAPACITY;
    goto cleanup;
  }

  status = compile_compute_program(glsl_src, &shader, &program, ledger, err_buf, err_buf_cap);
  if (status != ANIM_GL_OK) {
    goto cleanup;
  }

  glGenBuffers(3, bufs);
  bufs_allocated = 1;
  if (ledger) {
    for (int i = 0; i < 3; i++) {
      if (bufs[i] != 0) ledger->buffers_created++;
    }
  }
  if (bufs[0] == 0 || bufs[1] == 0 || bufs[2] == 0) {
    snprintf(err_buf, (size_t)err_buf_cap, "glGenBuffers(3) failed (glError=0x%x)", (unsigned)glGetError());
    status = ANIM_GL_ERR_GL;
    goto cleanup;
  }

  /* Binding 0: read-only vec4 samples (stride 16) */
  glBindBuffer(GL_SHADER_STORAGE_BUFFER, bufs[0]);
  glBufferData(GL_SHADER_STORAGE_BUFFER, (GLsizeiptr)in_bytes, in_samples_vec4, GL_STATIC_DRAW);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, bufs[0]);

  /* Binding 1: write-only float primal values (stride 4), pre-initialized with NaN sentinels */
  glBindBuffer(GL_SHADER_STORAGE_BUFFER, bufs[1]);
  glBufferData(GL_SHADER_STORAGE_BUFFER, (GLsizeiptr)val_bytes, out_values, GL_DYNAMIC_COPY);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, bufs[1]);

  /* Binding 2: write-only vec4 derivatives (stride 16), pre-initialized with NaN sentinels */
  glBindBuffer(GL_SHADER_STORAGE_BUFFER, bufs[2]);
  glBufferData(GL_SHADER_STORAGE_BUFFER, (GLsizeiptr)deriv_bytes, out_derivs_vec4, GL_DYNAMIC_COPY);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 2, bufs[2]);

  GLenum err = glGetError();
  if (err != GL_NO_ERROR) {
    snprintf(err_buf, (size_t)err_buf_cap, "GL error during SSBO upload: 0x%x", (unsigned)err);
    status = ANIM_GL_ERR_GL;
    goto cleanup;
  }

  glUseProgram(program);
  glDispatchCompute((GLuint)wg_count, 1, 1);
  glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT);

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, bufs[1]);
  glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)val_bytes, out_values);

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, bufs[2]);
  glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, (GLsizeiptr)deriv_bytes, out_derivs_vec4);

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, 0);
  glUseProgram(0);

  err = glGetError();
  if (err != GL_NO_ERROR) {
    snprintf(err_buf, (size_t)err_buf_cap, "GL error during compute dispatch/readback: 0x%x", (unsigned)err);
    status = ANIM_GL_ERR_GL;
    goto cleanup;
  }

cleanup:
  if (bufs_allocated) {
    for (int i = 0; i < 3; i++) {
      if (bufs[i] != 0) {
        glDeleteBuffers(1, &bufs[i]);
        if (ledger) ledger->buffers_destroyed++;
        bufs[i] = 0;
      }
    }
  }
  if (program != 0) {
    glDeleteProgram(program);
    if (ledger) ledger->programs_destroyed++;
    program = 0;
  }
  if (shader != 0) {
    glDeleteShader(shader);
    if (ledger) ledger->shaders_destroyed++;
    shader = 0;
  }
  close_egl_ctx(&ctx, ledger);
  return status;
}

AnimGlStatus anim_gl_scene_prepare(const char *glsl_src,
                                   const char *block_name,
                                   int32_t prefer_hardware,
                                   AnimGlSceneSession *session,
                                   AnimGlReflectedBlock *out_block,
                                   AnimGlDeviceInfo *out_info,
                                   AnimGlLedger *ledger,
                                   char *err_buf,
                                   int32_t err_buf_cap) {
  set_err(err_buf, err_buf_cap, "");
  if (session) memset(session, 0, sizeof(*session));
  if (out_block) memset(out_block, 0, sizeof(*out_block));
  if (out_info) memset(out_info, 0, sizeof(*out_info));

  if (!glsl_src || !block_name || !session || !out_block) {
    set_err(err_buf, err_buf_cap, "invalid arguments to anim_gl_scene_prepare");
    return ANIM_GL_ERR_INVALID;
  }

  EglCtx ctx = { EGL_NO_DISPLAY, EGL_NO_CONTEXT, EGL_NO_SURFACE, 0 };
  AnimGlDeviceInfo info;
  memset(&info, 0, sizeof(info));

  if (!open_egl_context(prefer_hardware, &ctx, &info, ledger, err_buf, err_buf_cap)) {
    return ANIM_GL_ERR_CONTEXT;
  }
  if (out_info) *out_info = info;

  GLuint shader = 0;
  GLuint program = 0;
  AnimGlStatus status = compile_compute_program(glsl_src, &shader, &program, ledger, err_buf, err_buf_cap);
  if (status != ANIM_GL_OK) {
    if (program != 0) {
      glDeleteProgram(program);
      if (ledger) ledger->programs_destroyed++;
    }
    if (shader != 0) {
      glDeleteShader(shader);
      if (ledger) ledger->shaders_destroyed++;
    }
    close_egl_ctx(&ctx, ledger);
    return status;
  }

  /* Reflect uniform block via OpenGL 4.3 Program Interface Query BEFORE any dispatch. */
  GLuint blk_idx = glGetProgramResourceIndex(program, GL_UNIFORM_BLOCK, block_name);
  if (blk_idx == GL_INVALID_INDEX) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "Uniform block '%s' not found in linked GL program", block_name);
    glDeleteProgram(program);
    if (ledger) ledger->programs_destroyed++;
    glDeleteShader(shader);
    if (ledger) ledger->shaders_destroyed++;
    close_egl_ctx(&ctx, ledger);
    return ANIM_GL_ERR_REFLECT;
  }

  copy_str(out_block->name, sizeof(out_block->name), block_name);

  const GLenum blk_props[3] = {
    GL_BUFFER_DATA_SIZE,
    GL_BUFFER_BINDING,
    GL_NUM_ACTIVE_VARIABLES
  };
  GLint blk_vals[3] = { 0, -1, 0 };
  glGetProgramResourceiv(program, GL_UNIFORM_BLOCK, blk_idx,
                         3, blk_props, 3, NULL, blk_vals);
  out_block->size = (int32_t)blk_vals[0];
  out_block->binding = (int32_t)blk_vals[1];
  GLint num_vars = blk_vals[2];

  if (num_vars > ANIM_GL_MAX_REFLECTED_FIELDS) {
    num_vars = ANIM_GL_MAX_REFLECTED_FIELDS;
  }
  out_block->num_fields = (int32_t)num_vars;

  if (num_vars > 0) {
    GLint var_indices[ANIM_GL_MAX_REFLECTED_FIELDS];
    const GLenum active_prop = GL_ACTIVE_VARIABLES;
    glGetProgramResourceiv(program, GL_UNIFORM_BLOCK, blk_idx,
                           1, &active_prop, num_vars, NULL, var_indices);

    const GLenum var_props[4] = {
      GL_OFFSET,
      GL_TYPE,
      GL_ARRAY_SIZE,
      GL_ARRAY_STRIDE
    };

    for (GLint i = 0; i < num_vars; i++) {
      GLuint vidx = (GLuint)var_indices[i];
      GLsizei name_len = 0;
      glGetProgramResourceName(program, GL_UNIFORM, vidx,
                               (GLsizei)sizeof(out_block->fields[i].name),
                               &name_len, out_block->fields[i].name);
      GLint vvals[4] = { -1, 0, 1, 0 };
      glGetProgramResourceiv(program, GL_UNIFORM, vidx,
                             4, var_props, 4, NULL, vvals);
      out_block->fields[i].offset = (int32_t)vvals[0];
      out_block->fields[i].gl_type = (uint32_t)vvals[1];
      out_block->fields[i].array_size = (int32_t)vvals[2];
      out_block->fields[i].array_stride = (int32_t)vvals[3];
    }
  }

  GLenum err = glGetError();
  if (err != GL_NO_ERROR) {
    snprintf(err_buf, (size_t)err_buf_cap,
             "GL error during UBO reflection: 0x%x", (unsigned)err);
    glDeleteProgram(program);
    if (ledger) ledger->programs_destroyed++;
    glDeleteShader(shader);
    if (ledger) ledger->shaders_destroyed++;
    close_egl_ctx(&ctx, ledger);
    return ANIM_GL_ERR_REFLECT;
  }

  session->display = (void *)ctx.dpy;
  session->context = (void *)ctx.ctx;
  session->surface = (void *)ctx.surf;
  session->shader = (uint32_t)shader;
  session->program = (uint32_t)program;
  session->active = 1;
  return ANIM_GL_OK;
}

AnimGlStatus anim_gl_scene_execute(AnimGlSceneSession *session,
                                   const uint8_t *ubo_bytes,
                                   int32_t ubo_size,
                                   float *out_vals,
                                   int32_t out_float_count,
                                   AnimGlLedger *ledger,
                                   char *err_buf,
                                   int32_t err_buf_cap) {
  set_err(err_buf, err_buf_cap, "");
  if (!session || !session->active || !ubo_bytes || ubo_size <= 0 || !out_vals || out_float_count <= 0) {
    set_err(err_buf, err_buf_cap, "invalid arguments to anim_gl_scene_execute");
    return ANIM_GL_ERR_INVALID;
  }

  GLuint bufs[2] = { 0, 0 };
  AnimGlStatus status = ANIM_GL_OK;
  const GLsizeiptr ssbo_bytes = (GLsizeiptr)out_float_count * (GLsizeiptr)sizeof(float);

  glGenBuffers(2, bufs);
  if (ledger) {
    for (int i = 0; i < 2; i++) {
      if (bufs[i] != 0) ledger->buffers_created++;
    }
  }
  if (bufs[0] == 0 || bufs[1] == 0) {
    snprintf(err_buf, (size_t)err_buf_cap, "glGenBuffers(2) failed in scene sentinel (glError=0x%x)", (unsigned)glGetError());
    status = ANIM_GL_ERR_GL;
    goto cleanup;
  }

  /* Binding 0: std140 Scene UBO */
  glBindBuffer(GL_UNIFORM_BUFFER, bufs[0]);
  glBufferData(GL_UNIFORM_BUFFER, (GLsizeiptr)ubo_size, ubo_bytes, GL_STATIC_DRAW);
  glBindBufferBase(GL_UNIFORM_BUFFER, 0, bufs[0]);

  /* Binding 1: std430 sentinel readback SSBO (pre-filled with NaN sentinels) */
  glBindBuffer(GL_SHADER_STORAGE_BUFFER, bufs[1]);
  glBufferData(GL_SHADER_STORAGE_BUFFER, ssbo_bytes, out_vals, GL_DYNAMIC_COPY);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, bufs[1]);

  glUseProgram((GLuint)session->program);
  glDispatchCompute(1, 1, 1);
  glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT);

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, bufs[1]);
  glGetBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, ssbo_bytes, out_vals);

  glBindBuffer(GL_SHADER_STORAGE_BUFFER, 0);
  glBindBuffer(GL_UNIFORM_BUFFER, 0);
  glUseProgram(0);

  GLenum err = glGetError();
  if (err != GL_NO_ERROR) {
    snprintf(err_buf, (size_t)err_buf_cap, "GL error during scene sentinel dispatch/readback: 0x%x", (unsigned)err);
    status = ANIM_GL_ERR_GL;
    goto cleanup;
  }

cleanup:
  for (int i = 0; i < 2; i++) {
    if (bufs[i] != 0) {
      glDeleteBuffers(1, &bufs[i]);
      if (ledger) ledger->buffers_destroyed++;
      bufs[i] = 0;
    }
  }
  return status;
}

void anim_gl_scene_destroy(AnimGlSceneSession *session, AnimGlLedger *ledger) {
  if (!session || !session->active) return;

  if (session->program != 0) {
    GLuint p = (GLuint)session->program;
    glDeleteProgram(p);
    if (ledger) ledger->programs_destroyed++;
    session->program = 0;
  }
  if (session->shader != 0) {
    GLuint s = (GLuint)session->shader;
    glDeleteShader(s);
    if (ledger) ledger->shaders_destroyed++;
    session->shader = 0;
  }

  EglCtx ctx;
  ctx.dpy = (EGLDisplay)session->display;
  ctx.ctx = (EGLContext)session->context;
  ctx.surf = (EGLSurface)session->surface;
  ctx.initialized = (ctx.dpy != EGL_NO_DISPLAY) ? 1 : 0;
  close_egl_ctx(&ctx, ledger);

  session->display = NULL;
  session->context = NULL;
  session->surface = NULL;
  session->active = 0;
}
