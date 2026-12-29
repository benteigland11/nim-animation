#ifndef ANIM_GPU_SESSION_H
#define ANIM_GPU_SESSION_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
  ANIM_SESSION_OK = 0,
  ANIM_SESSION_ERR_CONTEXT = 1,
  ANIM_SESSION_ERR_COMPILE = 2,
  ANIM_SESSION_ERR_LINK = 3,
  ANIM_SESSION_ERR_GL = 4,
  ANIM_SESSION_ERR_CAPACITY = 5,
  ANIM_SESSION_ERR_LOST = 6,
  ANIM_SESSION_ERR_STALE_HANDLE = 7,
  ANIM_SESSION_ERR_INVALID = 8
} AnimSessionStatus;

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
  int32_t queries_created;
  int32_t queries_destroyed;
} AnimSessionLedger;

typedef struct {
  char vendor[256];
  char renderer[256];
  char driver[256];
  char gl_version[256];
  char glsl_version[256];
  char platform[64];
  int32_t gl_major;
  int32_t gl_minor;
  int32_t is_software;
  int32_t is_discrete;
  int32_t device_index;
  int32_t candidate_count;
  int32_t max_wg_count_x;
  int32_t max_wg_count_y;
  int32_t max_wg_invocations;
  int64_t max_ssbo_block_size;
} AnimSessionDeviceInfo;

#define ANIM_GPU_MAX_PROGRAM_SLOTS 16

typedef struct {
  uint32_t gl_program;
  uint32_t generation;
  int32_t occupied;
} AnimProgramSlot;

typedef struct {
  void *display;
  void *context;
  void *surface;
  int32_t active;
  int32_t context_lost;
  uint32_t context_generation;
  int32_t prefer_hardware;

  /* Persistent cached compute programs with generation-counted handles. */
  AnimProgramSlot programs[ANIM_GPU_MAX_PROGRAM_SLOTS];

  /* Persistent reusable GPU buffers + GL_TIME_ELAPSED timer query. */
  uint32_t ubo_camera;
  uint32_t ssbo_boxes;
  int32_t ssbo_boxes_capacity;
  uint32_t ssbo_rgba;
  uint32_t ssbo_depth;
  uint32_t ssbo_labels;
  int32_t frame_width;
  int32_t frame_height;
  uint32_t timer_query;

  AnimSessionDeviceInfo info;
} AnimGpuSession;

typedef struct {
  double upload_ms;
  double gpu_exec_ms;
  double readback_ms;
  double total_ms;
} AnimGpuFrameTiming;

/* Enumerate all EGL devices that support OpenGL 4.3+ compute cleanly,
 * returning the number of devices written into out_devices (up to max_devices). */
int32_t anim_gpu_enumerate_devices(
    AnimSessionDeviceInfo *out_devices,
    int32_t max_devices,
    AnimSessionLedger *ledger);

/* Initialize persistent EGL + OpenGL 4.3+ compute session, selecting the
 * fastest physical hardware GPU (e.g. discrete Navi 31 RX 7900 XTX over XT/iGPU)
 * when prefer_hardware != 0 and LIBGL_ALWAYS_SOFTWARE != "1". */
AnimSessionStatus anim_gpu_session_init(
    AnimGpuSession *sess,
    int32_t prefer_hardware,
    AnimSessionLedger *ledger,
    char *err_buf,
    int32_t err_buf_cap);

/* Destroy all live GL/EGL objects on the session cleanly (liveTotal -> 0). */
void anim_gpu_session_destroy(
    AnimGpuSession *sess,
    AnimSessionLedger *ledger);

/* Simulate context loss (SPEC §10): tears down all live GL handles, bumps
 * generation counters so all prior HandleIds become stale, and marks lost. */
void anim_gpu_session_invalidate(
    AnimGpuSession *sess,
    AnimSessionLedger *ledger);

/* Compile & link a compute shader into a generation-counted program slot. */
AnimSessionStatus anim_gpu_session_create_program(
    AnimGpuSession *sess,
    const char *glsl_src,
    uint32_t *out_slot,
    uint32_t *out_gen,
    AnimSessionLedger *ledger,
    char *err_buf,
    int32_t err_buf_cap);

/* Release a single program slot, bumping its generation so old handles fail. */
AnimSessionStatus anim_gpu_session_release_program(
    AnimGpuSession *sess,
    uint32_t slot,
    uint32_t gen,
    AnimSessionLedger *ledger);

/* Check if (slot, gen) is currently valid on this live session. */
int32_t anim_gpu_session_is_program_valid(
    const AnimGpuSession *sess,
    uint32_t slot,
    uint32_t gen);

/* Render one frame using a cached program slot (verifying slot + generation),
 * persistent reusable UBO + SSBOs, and GL_TIME_ELAPSED GPU timer query. */
AnimSessionStatus anim_gpu_session_render_frame(
    AnimGpuSession *sess,
    uint32_t prog_slot,
    uint32_t prog_gen,
    const float *camera_ubo_floats,   /* 48 floats = 192 bytes (12 vec4s) */
    const float *boxes_ssbo_floats,   /* box_count * 24 floats = 96 bytes/box */
    int32_t box_count,
    int32_t width,
    int32_t height,
    float *out_rgba,                  /* width * height * 4 floats */
    float *out_depth,                 /* width * height floats */
    uint32_t *out_labels,             /* width * height uint32s */
    AnimGpuFrameTiming *out_timing,
    AnimSessionLedger *ledger,
    char *err_buf,
    int32_t err_buf_cap);

#ifdef __cplusplus
}
#endif

#endif /* ANIM_GPU_SESSION_H */
