#ifndef ANIM_GL_BACKEND_H
#define ANIM_GL_BACKEND_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
  ANIM_GL_OK = 0,
  ANIM_GL_ERR_CONTEXT = 1,
  ANIM_GL_ERR_CAPACITY = 2,
  ANIM_GL_ERR_COMPILE = 3,
  ANIM_GL_ERR_LINK = 4,
  ANIM_GL_ERR_GL = 5,
  ANIM_GL_ERR_REFLECT = 6,
  ANIM_GL_ERR_INVALID = 7
} AnimGlStatus;

typedef struct {
  int32_t displays_created;
  int32_t displays_destroyed;
  int32_t contexts_created;
  int32_t contexts_destroyed;
  int32_t surfaces_created;
  int32_t surfaces_destroyed;
  int32_t shaders_created;
  int32_t shaders_destroyed;
  int32_t programs_created;
  int32_t programs_destroyed;
  int32_t buffers_created;
  int32_t buffers_destroyed;
} AnimGlLedger;

typedef struct {
  char vendor[256];
  char renderer[256];
  char driver[256];
  char gl_version[256];
  char glsl_version[256];
  char egl_version[128];
  char egl_vendor[128];
  char platform[64];
  int32_t gl_major;
  int32_t gl_minor;
  int32_t is_software;
  int32_t max_wg_count[3];
  int32_t max_wg_size[3];
  int32_t max_wg_invocations;
  int32_t max_ssbo_bindings;
  int64_t max_ssbo_block_size;
  int32_t max_ubo_block_size;
  int32_t ubo_offset_alignment;
  int32_t ssbo_offset_alignment;
} AnimGlDeviceInfo;

#define ANIM_GL_MAX_REFLECTED_FIELDS 32

typedef struct {
  char name[128];
  int32_t offset;
  uint32_t gl_type;
  int32_t array_size;
  int32_t array_stride;
} AnimGlReflectedField;

typedef struct {
  char name[128];
  int32_t binding;
  int32_t size;
  int32_t num_fields;
  AnimGlReflectedField fields[ANIM_GL_MAX_REFLECTED_FIELDS];
} AnimGlReflectedBlock;

typedef struct {
  void *display;
  void *context;
  void *surface;
  uint32_t shader;
  uint32_t program;
  int32_t active;
} AnimGlSceneSession;

/* Probe EGL + OpenGL 4.3+ compute capabilities and clean up completely. */
AnimGlStatus anim_gl_probe(
    int32_t prefer_hardware,
    AnimGlDeviceInfo *out_info,
    AnimGlLedger *ledger,
    char *err_buf,
    int32_t err_buf_cap);

/* Execute the exact 3-buffer std430 kernel compute contract (SPEC §8.2):
 *   binding 0: read-only vec4 samples (stride 16)
 *   binding 1: write-only float primal values (stride 4)
 *   binding 2: write-only vec4 derivatives (stride 16)
 * out_values and out_derivs_vec4 must be pre-initialized with NaN sentinels.
 */
AnimGlStatus anim_gl_dispatch_kernel(
    const char *glsl_src,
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
    int32_t err_buf_cap);

/* Phase 1 of std140 Scene sentinel pass: compile, link, and reflect UBO layout
 * via OpenGL 4.3 glGetProgramResourceiv BEFORE any UBO upload or dispatch. */
AnimGlStatus anim_gl_scene_prepare(
    const char *glsl_src,
    const char *block_name,
    int32_t prefer_hardware,
    AnimGlSceneSession *session,
    AnimGlReflectedBlock *out_block,
    AnimGlDeviceInfo *out_info,
    AnimGlLedger *ledger,
    char *err_buf,
    int32_t err_buf_cap);

/* Phase 2 of std140 Scene sentinel pass: upload packed UBO bytes to binding 0,
 * dispatch 1 workgroup writing to SSBO binding 1, issue memory barrier, readback. */
AnimGlStatus anim_gl_scene_execute(
    AnimGlSceneSession *session,
    const uint8_t *ubo_bytes,
    int32_t ubo_size,
    float *out_vals,
    int32_t out_float_count,
    AnimGlLedger *ledger,
    char *err_buf,
    int32_t err_buf_cap);

/* Destroy all resources owned by AnimGlSceneSession (safe to call on error/abort). */
void anim_gl_scene_destroy(
    AnimGlSceneSession *session,
    AnimGlLedger *ledger);

#ifdef __cplusplus
}
#endif

#endif /* ANIM_GL_BACKEND_H */
