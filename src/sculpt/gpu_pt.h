#ifndef SCULPT_GPU_PT_H
#define SCULPT_GPU_PT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SCULPT_GPU_MAX_SSBOS 14

typedef struct {
  int32_t displays_created, displays_destroyed;
  int32_t contexts_created, contexts_destroyed;
  int32_t surfaces_created, surfaces_destroyed;
  int32_t programs_created, programs_destroyed;
  int32_t buffers_created, buffers_destroyed;
  int32_t queries_created, queries_destroyed;
} SculptGpuLedger;

typedef struct {
  char vendor[256];
  char renderer[256];
  char platform[64];
  int32_t is_discrete;
  int32_t is_software;
  int32_t device_index;
  int32_t candidate_count;
  int64_t max_ssbo_bytes;
} SculptGpuDevice;

typedef struct {
  void *display;
  void *context;
  void *surface;
  int32_t active;
  uint32_t program, refit_program;
  uint32_t ssbos[SCULPT_GPU_MAX_SSBOS];
  int64_t ssbo_caps[SCULPT_GPU_MAX_SSBOS];
  uint32_t timer_query;
  SculptGpuDevice info;
  void *finish;
  uint32_t staging; /* host memory the card copies into, kept mapped */
  int64_t staging_cap;
  void *staging_map;
} SculptGpuPt;

/* Select discrete GPU (prefer RX 7900 XTX > RX 7900 XT > iGPU > llvmpipe), or specific device_idx >= 0. */
int32_t sculpt_gpu_init(SculptGpuPt *pt, int32_t prefer_hardware, int32_t force_device_idx,
                        SculptGpuLedger *ledger, char *err_buf, int32_t err_cap);

void sculpt_gpu_destroy(SculptGpuPt *pt, SculptGpuLedger *ledger);

int32_t sculpt_gpu_compile(SculptGpuPt *pt, const char *glsl_src,
                           SculptGpuLedger *ledger, char *err_buf, int32_t err_cap);

int32_t sculpt_gpu_upload_ssbo(SculptGpuPt *pt, int32_t slot, const void *data, int64_t bytes,
                               SculptGpuLedger *ledger, char *err_buf, int32_t err_cap);
int32_t sculpt_gpu_patch_floats(SculptGpuPt *pt, int32_t slot, const float *data, int64_t size,
                                const uint32_t *ranges, int32_t count, char *err_buf, int32_t err_cap);

int32_t sculpt_gpu_alloc_ssbo(SculptGpuPt *pt, int32_t slot, int64_t bytes,
                              SculptGpuLedger *ledger, char *err_buf, int32_t err_cap);

int32_t sculpt_gpu_refit(SculptGpuPt *pt, const char *source, const uint32_t *counts,
                         uint32_t batches, double *ms, SculptGpuLedger *ledger,
                         char *err_buf, int32_t err_cap);

void sculpt_finish_close(SculptGpuPt *pt, SculptGpuLedger *ledger);
int32_t sculpt_finish_open(SculptGpuPt *pt, const char *source, void **ptrs, int64_t bytes,
                           SculptGpuLedger *ledger, char *err, int cap);
/* film=0 returns linear float4, 1 returns graded float4, 2 returns packed
 * sRGB bytes. Supply the exact output capacity for the chosen mode. */
int32_t sculpt_finish_read(SculptGpuPt *pt, int w, int h, void *settings, int size,
                          void *poses, int length, int scale, int feedback, int glow, int film, float *linear,
                          void *result, uint64_t bytes, double *ms, char *err, int cap);

int32_t sculpt_gpu_submit(SculptGpuPt *pt, uint32_t gx, uint32_t gy, uint32_t rows,
                          int shared, int overlap_bands, char *err_buf, int32_t err_cap);
int32_t sculpt_gpu_wait(SculptGpuPt *pt, int shared, double *out_gpu_ms,
                        char *err_buf, int32_t err_cap);

int32_t sculpt_gpu_readback_ssbo(SculptGpuPt *pt, int32_t slot, void *dst, int64_t bytes,
                                 char *err_buf, int32_t err_cap);

#ifdef __cplusplus
}
#endif
#endif
