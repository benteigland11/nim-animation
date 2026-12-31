/* The GPU renderer on a Mac. The same functions as gpu_pt.c and gpu_finish.inc, over Metal.
 *
 * There is one set of shaders. The engine hands over the GLSL it would give OpenGL, and it is
 * translated here: glslang makes SPIR-V, spirv-cross makes Metal, and the result is kept in the
 * user's cache folder. Buffers live in memory both processors see, so nothing is copied to a card.
 * GL's numbered binding points are kept as a table, so each pass reads what it reads on Linux. */
#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include "gpu_pt.h"

enum { COLOR, ALBEDO, NORMAL, CLEAN, SETTINGS, MOTION, PREV, NEXT, LOW, TMP, RESOLVED_Z, RESOLVED_ID, UNCERTAINTY, SUM, KEEP_Z, KEEP_ID, NF };
enum { HOST_SLOT = 30, SLOTS = 16 }; /* Metal has 31 buffer slots. The last carries the loose uniform. */

@interface SculptProgram : NSObject
@property id<MTLComputePipelineState> pipeline;
@property MTLSize group;
@end
@implementation SculptProgram
@end

@interface SculptMetal : NSObject {
@public
  id<MTLDevice> device;
  id<MTLCommandQueue> queue;
  id<MTLBuffer> ssbo[SCULPT_GPU_MAX_SSBOS], bound[SLOTS], film[NF];
  SculptProgram *tracer, *refit, *finish, *gather;
  NSMutableArray<id<MTLCommandBuffer>> *flying;
  NSString *fault;
  double ms;
  BOOL open;
}
@end
@implementation SculptMetal
@end

static SculptMetal *state(SculptGpuPt *pt) { return (__bridge SculptMetal *)pt->context; }

static int32_t say(char *err, int cap, int32_t code, NSString *text) {
  if (err && cap > 0) snprintf(err, (size_t)cap, "%s", text.UTF8String);
  return code;
}

/* Wait for everything sent, add up the time it took and remember what went wrong. */
static BOOL drain(SculptMetal *m) {
  for (id<MTLCommandBuffer> work in m->flying) {
    [work waitUntilCompleted];
    const double took = 1000.0 * (work.GPUEndTime - work.GPUStartTime);
    m->ms += took;
    if (getenv("SCULPT_METAL_LOG")) fprintf(stderr, "metal %s %.1f ms%s\n", work.label.UTF8String ?: "?", took, work.error ? " FAILED" : "");
    if (work.status == MTLCommandBufferStatusError && !m->fault) m->fault = work.error.localizedDescription ?: @"unknown";
  }
  [m->flying removeAllObjects];
  return m->fault == nil;
}

static int32_t settle(SculptMetal *m, char *err, int cap, const char *what) {
  if (drain(m)) return 0;
  NSString *text = [NSString stringWithFormat:@"Metal %s error: %@", what, m->fault];
  m->fault = nil;
  return say(err, cap, 4, text);
}

static void send(SculptMetal *m, id<MTLCommandBuffer> work) {
  [work commit];
  [m->flying addObject:work];
}

static id<MTLComputeCommandEncoder> begin(SculptMetal *m, id<MTLCommandBuffer> work, SculptProgram *program) {
  work.label = program == m->tracer ? @"trace" : program == m->refit ? @"refit" : program == m->gather ? @"gather" : @"finish";
  /* A serial encoder: each dispatch sees what the one before it wrote. */
  id<MTLComputeCommandEncoder> pass = [work computeCommandEncoder];
  [pass setComputePipelineState:program.pipeline];
  for (int i = 0; i < SLOTS; i++) if (m->bound[i]) [pass setBuffer:m->bound[i] offset:0 atIndex:i];
  return pass;
}

static void dispatch(id<MTLComputeCommandEncoder> pass, SculptProgram *program, const void *host, size_t bytes, uint32_t x, uint32_t y) {
  [pass setBytes:host length:bytes atIndex:HOST_SLOT];
  [pass dispatchThreadgroups:MTLSizeMake(x, y, 1) threadsPerThreadgroup:program.group];
}

/* ---------------------------------------------------------------- shaders */

static NSString *tool(NSString *name) {
  /* build/mac/bin comes from tools/setup_mac.sh. A Homebrew one works as well. */
  NSMutableArray *folders = [NSMutableArray new];
  NSDictionary *env = NSProcessInfo.processInfo.environment;
  if (env[@"SCULPT_MAC_TOOLS"]) [folders addObject:env[@"SCULPT_MAC_TOOLS"]];
  NSString *repo = [[[@__FILE__ stringByDeletingLastPathComponent] stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
  [folders addObject:[repo stringByAppendingPathComponent:@"build/mac/bin"]];
  [folders addObject:@"build/mac/bin"];
  [folders addObjectsFromArray:[env[@"PATH"] ?: @"" componentsSeparatedByString:@":"]];
  [folders addObjectsFromArray:@[@"/opt/homebrew/bin", @"/usr/local/bin"]];
  for (NSString *folder in folders) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    if (folder.length && [NSFileManager.defaultManager isExecutableFileAtPath:path]) return path;
  }
  return nil;
}

static NSString *run(NSString *name, NSArray *arguments) {
  /* What it complained about, or nil when all went well. */
  NSString *path = tool(name);
  if (!path) return [NSString stringWithFormat:@"%@ is missing. Run tools/setup_mac.sh, or: brew install glslang spirv-cross", name];
  NSTask *task = [NSTask new];
  NSPipe *pipe = [NSPipe pipe];
  task.executableURL = [NSURL fileURLWithPath:path];
  task.arguments = arguments;
  task.standardOutput = pipe;
  task.standardError = pipe;
  NSError *error = nil;
  if (![task launchAndReturnError:&error]) return error.localizedDescription;
  NSData *said = [pipe.fileHandleForReading readDataToEndOfFile];
  [task waitUntilExit];
  if (task.terminationStatus == 0) return nil;
  return [NSString stringWithFormat:@"%@: %@", name, [[NSString alloc] initWithData:said encoding:NSUTF8StringEncoding]];
}

static NSString *swap(NSString *text, NSString *pattern, NSString *with) {
  NSRegularExpression *find = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
  return [find stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:with];
}

static uint32_t groupSide(NSString *text, NSString *axis) {
  NSRegularExpression *find = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"local_size_%@\\s*=\\s*(\\d+)", axis] options:0 error:nil];
  NSTextCheckingResult *hit = [find firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
  return hit ? (uint32_t)[text substringWithRange:[hit rangeAtIndex:1]].intValue : 1;
}

static NSString *translate(NSString *glsl, NSString **problem) {
  /* Metal has no loose uniforms. Put the one each shader has in a block of its own. */
  glsl = swap(glsl, @"layout\\(location\\s*=\\s*0\\)\\s*uniform\\s+(\\w+)\\s+(\\w+)\\s*;",
              [NSString stringWithFormat:@"layout(std140,binding=%d) uniform SculptHost { $1 $2; };", HOST_SLOT]);
  NSArray *options = @[@"--msl", @"--msl-version", @"30000", @"--msl-decoration-binding"];
  NSData *key = [[NSString stringWithFormat:@"1 %@\n%@", [options componentsJoinedByString:@" "], glsl] dataUsingEncoding:NSUTF8StringEncoding];
  unsigned char hash[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256(key.bytes, (CC_LONG)key.length, hash);
  NSMutableString *name = [NSMutableString new];
  for (int i = 0; i < 16; i++) [name appendFormat:@"%02x", hash[i]];

  NSFileManager *files = NSFileManager.defaultManager;
  NSString *cache = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"nim-animation/metal"];
  [files createDirectoryAtPath:cache withIntermediateDirectories:YES attributes:nil error:nil];
  NSString *kept = [cache stringByAppendingPathComponent:[name stringByAppendingString:@".metal"]];
  NSString *metal = [NSString stringWithContentsOfFile:kept encoding:NSUTF8StringEncoding error:nil];
  if (metal.length) return metal;

  NSString *work = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"sculpt-%@", NSUUID.UUID.UUIDString]];
  [files createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:nil];
  NSString *source = [work stringByAppendingPathComponent:@"shader.comp"], *spirv = [work stringByAppendingPathComponent:@"shader.spv"];
  NSString *made = [work stringByAppendingPathComponent:@"shader.metal"];
  [glsl writeToFile:source atomically:NO encoding:NSUTF8StringEncoding error:nil];
  *problem = run(@"glslang", @[@"-G", source, @"-o", spirv]);
  if (!*problem) *problem = run(@"spirv-cross", [@[spirv, @"--output", made] arrayByAddingObjectsFromArray:options]);
  if (!*problem) {
    metal = [NSString stringWithContentsOfFile:made encoding:NSUTF8StringEncoding error:nil];
    if (!metal.length) *problem = @"spirv-cross wrote nothing";
    else [metal writeToFile:kept atomically:YES encoding:NSUTF8StringEncoding error:nil];
  }
  [files removeItemAtPath:work error:nil];
  return *problem ? nil : metal;
}

static int32_t compile(SculptMetal *m, const char *source, SculptProgram *__strong *into, SculptGpuLedger *ledger, char *err, int cap) {
  @autoreleasepool {
    NSString *glsl = @(source), *problem = nil, *metal = translate(glsl, &problem);
    if (!metal) return say(err, cap, 2, problem);
    MTLCompileOptions *options = [MTLCompileOptions new];
    options.languageVersion = MTLLanguageVersion3_0;
    /* The shaders test for values that are not finite, which the fast setting assumes away. */
    options.fastMathEnabled = NO;
    NSError *error = nil;
    id<MTLLibrary> library = [m->device newLibraryWithSource:metal options:options error:&error];
    if (!library) return say(err, cap, 2, error.localizedDescription);
    id<MTLComputePipelineState> pipeline = [m->device newComputePipelineStateWithFunction:[library newFunctionWithName:@"main0"] error:&error];
    if (!pipeline) return say(err, cap, 3, error.localizedDescription);
    SculptProgram *program = [SculptProgram new];
    program.pipeline = pipeline;
    program.group = MTLSizeMake(groupSide(glsl, @"x"), groupSide(glsl, @"y"), groupSide(glsl, @"z"));
    if (program.group.width * program.group.height * program.group.depth > pipeline.maxTotalThreadsPerThreadgroup)
      return say(err, cap, 3, [NSString stringWithFormat:@"This shader fits only %lu threads in a group here", (unsigned long)pipeline.maxTotalThreadsPerThreadgroup]);
    if (ledger) { ledger->programs_created++; if (*into) ledger->programs_destroyed++; }
    *into = program;
    return 0;
  }
}

/* ---------------------------------------------------------------- tracing */

int32_t sculpt_gpu_init(SculptGpuPt *pt, int32_t prefer_hardware, int32_t force_device_idx, SculptGpuLedger *ledger, char *err, int32_t cap) {
  @autoreleasepool {
    memset(pt, 0, sizeof *pt);
    NSArray<id<MTLDevice>> *devices = MTLCopyAllDevices();
    int index = force_device_idx < 0 ? 0 : force_device_idx;
    if (index >= (int)devices.count) return say(err, cap, 1, @"No Metal GPU at that place");
    SculptMetal *m = [SculptMetal new];
    m->device = devices[index];
    m->queue = [m->device newCommandQueue];
    m->flying = [NSMutableArray new];
    if (!m->queue) return say(err, cap, 1, @"Metal would not open a queue");
    pt->context = (__bridge_retained void *)m;
    pt->active = 1;
    SculptGpuDevice *info = &pt->info;
    snprintf(info->vendor, sizeof info->vendor, "%s", [m->device.name hasPrefix:@"Apple"] ? "Apple" : "Metal");
    snprintf(info->renderer, sizeof info->renderer, "%s", m->device.name.UTF8String);
    snprintf(info->platform, sizeof info->platform, "Metal");
    /* Means a real GPU to render films on, which the one inside Apple's chips is. */
    info->is_discrete = 1;
    info->device_index = index;
    info->candidate_count = (int32_t)devices.count;
    info->max_ssbo_bytes = (int64_t)m->device.maxBufferLength;
    if (ledger) { ledger->displays_created++; ledger->contexts_created++; }
    return 0;
  }
}

static void closeFilm(SculptMetal *m, SculptGpuLedger *ledger) {
  if (!m->open) return;
  drain(m);
  for (int i = 0; i < NF; i++) {
    if (m->film[i] && ledger) ledger->buffers_destroyed++;
    for (int k = 0; k < SLOTS; k++) if (m->bound[k] && m->bound[k] == m->film[i]) m->bound[k] = nil;
    m->film[i] = nil;
  }
  if (ledger) ledger->programs_destroyed += (m->finish != nil) + (m->gather != nil);
  m->finish = m->gather = nil;
  m->open = NO;
}

void sculpt_finish_close(SculptGpuPt *pt, SculptGpuLedger *ledger) {
  if (!pt->context) return;
  closeFilm(state(pt), ledger);
  pt->finish = NULL;
}

void sculpt_gpu_destroy(SculptGpuPt *pt, SculptGpuLedger *ledger) {
  if (!pt || !pt->active) return;
  sculpt_finish_close(pt, ledger);
  SculptMetal *m = (__bridge_transfer SculptMetal *)pt->context;
  drain(m);
  if (ledger) {
    for (int i = 0; i < SCULPT_GPU_MAX_SSBOS; i++) if (m->ssbo[i]) ledger->buffers_destroyed++;
    ledger->programs_destroyed += (m->tracer != nil) + (m->refit != nil);
    ledger->contexts_destroyed++;
    ledger->displays_destroyed++;
  }
  memset(pt->ssbos, 0, sizeof pt->ssbos);
  memset(pt->ssbo_caps, 0, sizeof pt->ssbo_caps);
  pt->context = NULL;
  pt->active = 0;
}

int32_t sculpt_gpu_compile(SculptGpuPt *pt, const char *source, SculptGpuLedger *ledger, char *err, int32_t cap) {
  if (!pt || !pt->active || !source) return 1;
  SculptMetal *m = state(pt);
  int32_t rc = compile(m, source, &m->tracer, ledger, err, cap);
  if (!rc) pt->program = 1;
  return rc;
}

int32_t sculpt_gpu_upload_ssbo(SculptGpuPt *pt, int32_t slot, const void *data, int64_t bytes, SculptGpuLedger *ledger, char *err, int32_t cap) {
  if (!pt || !pt->active || slot < 0 || slot >= SCULPT_GPU_MAX_SSBOS) return 1;
  SculptMetal *m = state(pt);
  int32_t rc = settle(m, err, cap, "upload");
  if (rc) return rc;
  int64_t room = bytes > 0 ? bytes : 16;
  if (!m->ssbo[slot] || room > pt->ssbo_caps[slot]) {
    /* Geometry that is patched in place gets spare room, as in gpu_pt.c. */
    if (data && (slot == 6 || slot == 7 || slot == 12)) {
      int64_t roomy = (room + room / 16 + 65536) & ~(int64_t)15;
      if (roomy <= pt->info.max_ssbo_bytes) room = roomy;
    }
    if (!m->ssbo[slot] && ledger) ledger->buffers_created++;
    m->ssbo[slot] = nil;
    m->ssbo[slot] = [m->device newBufferWithLength:(NSUInteger)room options:MTLResourceStorageModeShared];
    if (!m->ssbo[slot]) return say(err, cap, 4, [NSString stringWithFormat:@"Metal has no room for %lld MB in slot %d", room / 1000000, slot]);
    pt->ssbos[slot] = (uint32_t)slot + 1;
    pt->ssbo_caps[slot] = room;
  }
  if (data && bytes > 0) memcpy(m->ssbo[slot].contents, data, (size_t)bytes);
  m->bound[slot] = m->ssbo[slot];
  return 0;
}

int32_t sculpt_gpu_alloc_ssbo(SculptGpuPt *pt, int32_t slot, int64_t bytes, SculptGpuLedger *ledger, char *err, int32_t cap) {
  return sculpt_gpu_upload_ssbo(pt, slot, NULL, bytes, ledger, err, cap);
}

int32_t sculpt_gpu_patch_floats(SculptGpuPt *pt, int32_t slot, const float *data, int64_t size, const uint32_t *ranges, int32_t count, char *err, int32_t cap) {
  if (!pt || !pt->active || (slot != 6 && slot != 7 && slot != 12) || !pt->ssbos[slot] ||
      size < 0 || size > pt->ssbo_caps[slot] / 4 || count < 0 || (count && (!data || !ranges))) return 1;
  SculptMetal *m = state(pt);
  int32_t rc = settle(m, err, cap, "geometry patch");
  if (rc) return rc;
  m->bound[slot] = m->ssbo[slot];
  float *to = m->ssbo[slot].contents;
  for (int i = 0; i < count; ++i, ranges += 2) {
    int64_t first = ranges[0], end = ranges[1];
    if (first >= end || end > size) return 1;
    memcpy(to + first, data + first, (size_t)(4 * (end - first)));
  }
  return 0;
}

int32_t sculpt_gpu_refit(SculptGpuPt *pt, const char *source, const uint32_t *counts, uint32_t batches, double *ms, SculptGpuLedger *ledger, char *err, int32_t cap) {
  if (!pt || !pt->active || !counts || !batches) return 1;
  SculptMetal *m = state(pt);
  if (!m->refit) {
    int32_t rc = compile(m, source, &m->refit, ledger, err, cap);
    if (rc) return rc;
    pt->refit_program = 1;
  }
  @autoreleasepool {
    drain(m);
    m->ms = 0;
    id<MTLCommandBuffer> work = [m->queue commandBuffer];
    id<MTLComputeCommandEncoder> pass = begin(m, work, m->refit);
    /* The first batch writes primitives. Every following batch depends only on lower levels. */
    uint32_t offset = 0;
    for (uint32_t i = 0; i < batches; ++i) {
      const uint32_t stride = i == 0 ? 5 : 1;
      for (uint32_t j = 0; j < counts[i];) {
        uint32_t n = counts[i] - j;
        if (n > 65535u * 128u) n = 65535u * 128u;
        const uint32_t host[4] = {offset, n, i, j};
        dispatch(pass, m->refit, host, sizeof host, (n + 127u) / 128u, 1);
        offset += stride * n;
        j += n;
      }
    }
    [pass endEncoding];
    send(m, work);
    int32_t rc = settle(m, err, cap, "refit");
    if (ms) *ms = m->ms;
    return rc;
  }
}

static void bindFilm(SculptMetal *m) {
  for (int i = 0; i < 3; i++) m->bound[5 + i] = m->film[i];
  if (m->film[UNCERTAINTY]) m->bound[12] = m->film[UNCERTAINTY];
}

static void bindScene(SculptMetal *m) {
  for (int i = 0; i < SCULPT_GPU_MAX_SSBOS; i++) m->bound[i] = m->ssbo[i];
}

int32_t sculpt_gpu_submit(SculptGpuPt *pt, uint32_t gx, uint32_t gy, uint32_t rows, int shared, int overlap_bands, char *err, int32_t cap) {
  if (!pt || !pt->active || !pt->program || rows == 0 || (shared && !pt->finish)) return 1;
  SculptMetal *m = state(pt);
  int32_t rc = settle(m, err, cap, "earlier");
  if (rc) return rc;
  m->ms = 0;
  bindScene(m);
  if (shared) bindFilm(m);
  /* One command buffer for each band, so that no single one keeps the screen waiting. */
  for (uint32_t start = 0; start < gy; start += rows) @autoreleasepool {
    const uint32_t count = gy - start < rows ? gy - start : rows, host[4] = {start, 0, 0, 0};
    id<MTLCommandBuffer> work = [m->queue commandBuffer];
    id<MTLComputeCommandEncoder> pass = begin(m, work, m->tracer);
    dispatch(pass, m->tracer, host, sizeof host, gx, count);
    [pass endEncoding];
    send(m, work);
  }
  return 0;
}

int32_t sculpt_gpu_wait(SculptGpuPt *pt, int shared, double *ms, char *err, int32_t cap) {
  SculptMetal *m = state(pt);
  int32_t rc = settle(m, err, cap, "dispatch");
  if (ms) *ms = m->ms;
  return rc;
}

int32_t sculpt_gpu_readback_ssbo(SculptGpuPt *pt, int32_t slot, void *dst, int64_t bytes, char *err, int32_t cap) {
  if (!pt || !pt->active || slot < 0 || slot >= SCULPT_GPU_MAX_SSBOS || !pt->ssbos[slot]) return 1;
  SculptMetal *m = state(pt);
  int32_t rc = settle(m, err, cap, "readback");
  if (rc) return rc;
  if (bytes > (int64_t)m->ssbo[slot].length) return say(err, cap, 4, @"Metal readback past the end of a buffer");
  memcpy(dst, m->ssbo[slot].contents, (size_t)bytes);
  return 0;
}

/* -------------------------------------------------------------- finishing */

int32_t sculpt_finish_open(SculptGpuPt *pt, const char *source, void **ptrs, int64_t bytes, SculptGpuLedger *ledger, char *err, int cap) {
  sculpt_finish_close(pt, ledger);
  SculptMetal *m = state(pt);
  drain(m);
  int32_t rc = compile(m, source, &m->finish, ledger, err, cap);
  if (rc) return rc;
  m->open = YES;
  pt->finish = pt->context;
  /* The denoiser owns these four pictures. Look at the same memory through buffers of our own. */
  for (int i = 0; i < 4; i++) {
    m->film[i] = [m->device newBufferWithBytesNoCopy:ptrs[i] length:(NSUInteger)bytes options:MTLResourceStorageModeShared deallocator:nil];
    if (!m->film[i]) return say(err, cap, 1, [NSString stringWithFormat:@"Metal cannot share denoiser picture %d", i]);
    const uint32_t marker = 0x53500000u + (uint32_t)i;
    memcpy(m->film[i].contents, &marker, 4);
    if (ledger) ledger->buffers_created++;
  }
  return 0;
}

static BOOL filmBuffer(SculptMetal *m, int id, int slot, size_t bytes, const void *data) {
  if (m->film[id].length < bytes) m->film[id] = [m->device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
  if (!m->film[id]) return NO;
  if (data) memcpy(m->film[id].contents, data, bytes);
  if (slot >= 0) m->bound[slot] = m->film[id];
  return YES;
}

static void copyWords(id<MTLCommandBuffer> work, id<MTLBuffer> from, id<MTLBuffer> to, size_t bytes) {
  id<MTLBlitCommandEncoder> blit = [work blitCommandEncoder];
  [blit copyFromBuffer:from sourceOffset:0 toBuffer:to destinationOffset:0 size:bytes];
  [blit endEncoding];
}

int32_t sculpt_finish_gather(SculptGpuPt *pt, const char *source, int64_t pixels, int slice, int slices, int middle, SculptGpuLedger *ledger, char *err, int cap) {
  SculptMetal *m = state(pt);
  if (!m->open || slice < 0 || slice >= slices) return say(err, cap, 1, @"No open exposure");
  if (!m->gather) {
    int32_t rc = compile(m, source, &m->gather, ledger, err, cap);
    if (rc) return rc;
  }
  @autoreleasepool {
    int32_t rc = settle(m, err, cap, "earlier");
    if (rc) return rc;
    const size_t n = (size_t)pixels;
    const BOOL last = slice == slices - 1;
    if (!filmBuffer(m, SUM, 0, n * 48, NULL) || !filmBuffer(m, KEEP_Z, -1, n * 4, NULL) || !filmBuffer(m, KEEP_ID, -1, n * 4, NULL))
      return say(err, cap, 1, @"Metal has no room for the exposure");
    for (int i = 0; i < 3; i++) m->bound[5 + i] = m->film[i];
    id<MTLCommandBuffer> work = [m->queue commandBuffer];
    id<MTLComputeCommandEncoder> pass = begin(m, work, m->gather);
    const int32_t host[4] = {(int32_t)pixels, 0, slice, slices};
    dispatch(pass, m->gather, host, sizeof host, (uint32_t)((pixels + 127) / 128), 1);
    [pass endEncoding];
    if (slice == middle && !last) for (int i = 0; i < 2; i++) copyWords(work, m->ssbo[8 + i], m->film[KEEP_Z + i], n * 4);
    if (last && slice != middle) for (int i = 0; i < 2; i++) copyWords(work, m->film[KEEP_Z + i], m->ssbo[8 + i], n * 4);
    send(m, work);
    /* The denoiser reads these pictures through a queue of its own. */
    rc = settle(m, err, cap, "exposure");
    bindScene(m);
    return rc;
  }
}

static void filmPass(id<MTLComputeCommandEncoder> pass, SculptMetal *m, int step, int band, int w, int h) {
  const int32_t host[4] = {step, band, 0, 0};
  dispatch(pass, m->finish, host, sizeof host, (uint32_t)(w + 7) / 8, (uint32_t)(h + 7) / 8);
}

static void filmPasses(SculptMetal *m, id<MTLCommandBuffer> work, int w, int h, int glow, int packed) {
  const int a = (w + 3) / 4, b = (h + 3) / 4;
  id<MTLComputeCommandEncoder> pass = begin(m, work, m->finish);
  if (glow) {
    filmPass(pass, m, 2, 0, a, b);
    for (int band = 0; band < 3; band++) {
      filmPass(pass, m, 3, band, a, b);
      filmPass(pass, m, 4, band, a, b);
      filmPass(pass, m, 5, band, w, h);
    }
  }
  filmPass(pass, m, 6, 0, w, h);
  if (packed) filmPass(pass, m, 7, 0, (w + 3) / 4, h);
  [pass endEncoding];
}

static BOOL filmInvalid(SculptMetal *m) { return ((const uint32_t *)m->film[SETTINGS].contents)[6] != 0; }

int32_t sculpt_finish_paint(SculptGpuPt *pt, int w, int h, int glow, int film, const float *linear, int first, int rows, void *result, uint64_t bytes, double *ms, char *err, int cap) {
  SculptMetal *m = state(pt);
  const size_t n = (size_t)w * h, row = (size_t)w * 16;
  const int packed = film == 2;
  if (!m->open || !film || !result || bytes != n * (packed ? 3 : 16) || first < 0 || rows < 0 || first + rows > h) return say(err, cap, 1, @"Invalid painted picture");
  @autoreleasepool {
    int32_t rc = settle(m, err, cap, "earlier");
    if (rc) return rc;
    m->ms = 0;
    if (rows) memcpy((char *)m->film[COLOR].contents + first * row, linear + (size_t)first * w * 4, rows * row);
    const size_t blur = glow ? (size_t)((w + 3) / 4) * ((h + 3) / 4) * 16 : 16;
    if (!filmBuffer(m, SETTINGS, 0, 16, NULL) || !filmBuffer(m, LOW, 10, blur, NULL) || !filmBuffer(m, TMP, 11, blur, NULL) ||
        (packed && !filmBuffer(m, RESOLVED_ID, 13, n * 4, NULL))) return say(err, cap, 1, @"Metal has no room to finish");
    m->bound[4] = m->film[COLOR];
    id<MTLCommandBuffer> work = [m->queue commandBuffer];
    filmPasses(m, work, w, h, glow, packed);
    send(m, work);
    rc = settle(m, err, cap, "finishing");
    if (ms) *ms = m->ms;
    if (!rc) memcpy(result, m->film[packed ? RESOLVED_ID : COLOR].contents, bytes);
    bindScene(m);
    if (!rc && filmInvalid(m)) return say(err, cap, 1, @"Nonfinite overlay");
    return rc;
  }
}

int32_t sculpt_finish_read(SculptGpuPt *pt, int w, int h, void *settings, int size, void *poses, int length, int scale, int feedback, int glow, int film, float *linear, void *result, uint64_t bytes, double *ms, char *err, int cap) {
  SculptMetal *m = state(pt);
  const int a = (w + 3) / 4, b = (h + 3) / 4;
  const size_t n = (size_t)w * h, history = n * scale * scale * 48, blur = glow ? (size_t)a * b * 16 : 16;
  const int packed = film == 2;
  if (!result || bytes != n * (packed ? 3 : 16)) return say(err, cap, 1, @"Invalid film readback size");
  @autoreleasepool {
    int32_t rc = settle(m, err, cap, "earlier");
    if (rc) return rc;
    m->ms = 0;
    BOOL room = filmBuffer(m, SETTINGS, 0, size, settings) && filmBuffer(m, MOTION, 1, length, poses) &&
                filmBuffer(m, PREV, 2, history, NULL) && filmBuffer(m, NEXT, 3, history, NULL) && filmBuffer(m, TMP, 11, blur, NULL);
    if (room && scale == 2) room = filmBuffer(m, RESOLVED_Z, 12, n * 4, NULL);
    if (room && (scale == 2 || packed)) room = filmBuffer(m, RESOLVED_ID, 13, n * 4, NULL);
    /* Pass zero records one vec4 for each tracer workgroup. Bloom takes over the binding after it. */
    if (room && feedback) room = filmBuffer(m, UNCERTAINTY, 10, (size_t)((w * scale + 3) / 4) * ((h * scale + 7) / 8) * 16, NULL);
    if (room && (!feedback || glow)) room = filmBuffer(m, LOW, feedback ? -1 : 10, blur, NULL);
    if (!room) return say(err, cap, 1, @"Metal has no room to finish");
    m->bound[4] = m->film[COLOR];
    m->bound[5] = m->film[CLEAN];
    m->bound[6] = m->film[ALBEDO];
    m->bound[7] = m->film[NORMAL];
    m->bound[8] = m->ssbo[8];
    m->bound[9] = m->ssbo[9];
    id<MTLCommandBuffer> work = [m->queue commandBuffer];
    id<MTLComputeCommandEncoder> pass = begin(m, work, m->finish);
    filmPass(pass, m, 0, 0, w * scale, h * scale);
    if (feedback && glow) {
      m->bound[10] = m->film[LOW];
      [pass setBuffer:m->film[LOW] offset:0 atIndex:10];
    }
    filmPass(pass, m, 1, 0, w, h);
    [pass endEncoding];
    if (scale == 2 && !packed) for (int i = 0; i < 2; i++) copyWords(work, m->film[RESOLVED_Z + i], m->ssbo[8 + i], n * 4);
    if (linear) {
      send(m, work);
      rc = settle(m, err, cap, "finishing");
      if (rc) return rc;
      memcpy(linear, m->film[COLOR].contents, n * 16);
      work = [m->queue commandBuffer];
    }
    if (film) filmPasses(m, work, w, h, glow, packed);
    send(m, work);
    rc = settle(m, err, cap, "finishing");
    if (ms) *ms = m->ms;
    if (!rc) memcpy(result, m->film[packed ? RESOLVED_ID : COLOR].contents, bytes);
    id<MTLBuffer> older = m->film[PREV];
    m->film[PREV] = m->film[NEXT];
    m->film[NEXT] = older;
    bindScene(m);
    if (!rc && filmInvalid(m)) return say(err, cap, 1, @"Nonfinite denoiser output");
    return rc;
  }
}
