/* Included by gpu_pt.c. The EGL context owns the GL views. OIDN owns the HIP
 * allocations. Keep these buffers separate from the refitter's scratch space. */
#include <dlfcn.h>
#include <unistd.h>

enum { COLOR, ALBEDO, NORMAL, CLEAN, SETTINGS, MOTION, PREV, NEXT, LOW, TMP, RESOLVED_Z, RESOLVED_ID, UNCERTAINTY, SUM, KEEP_Z, KEEP_ID, NF };
typedef struct {
  GLuint program, gather, buf[NF], rayMap;
  size_t cap[NF];
} FinishGL;

void sculpt_finish_close(SculptGpuPt *pt, SculptGpuLedger *ledger) {
  FinishGL *f = pt->finish;
  if (!f) return;
  for (int i=0; i<NF; ++i) {
    if (f->buf[i]) {
      glDeleteBuffers(1, &f->buf[i]);
      if (ledger) ledger->buffers_destroyed++;
    }
  }
  for (int i=0; i<2; ++i) {
    GLuint program=i?f->gather:f->program;
    if (!program) continue;
    glDeleteProgram(program);
    if (ledger) ledger->programs_destroyed++;
  }
  free(f);
  pt->finish=NULL;
}

static void bind_finish(SculptGpuPt *pt) {
  FinishGL *f=pt->finish;
  for (int i=0; i<3; ++i)
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 5+i, f->buf[i]);
  // The work list at 12 is only used by refit. Restore it after finishing.
  if (f->cap[UNCERTAINTY])
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER,12,f->buf[UNCERTAINTY]);
}

static int shared_views(FinishGL *f, void **ptrs, size_t bytes, char *err, int cap) {
  // Resolve the optional HIP bridge only when explicitly requested.
  void *lib=dlopen("libamdhip64.so",RTLD_LOCAL|RTLD_LAZY);
  typedef int (*ExportRange)(void *,void *,size_t,int,unsigned long long);
  ExportRange exportRange=lib?(ExportRange)dlsym(lib,"hipMemGetHandleForAddressRange"):NULL;
  PFNGLCREATEMEMORYOBJECTSEXTPROC create=(PFNGLCREATEMEMORYOBJECTSEXTPROC)eglGetProcAddress("glCreateMemoryObjectsEXT");
  PFNGLIMPORTMEMORYFDEXTPROC import=(PFNGLIMPORTMEMORYFDEXTPROC)eglGetProcAddress("glImportMemoryFdEXT");
  PFNGLBUFFERSTORAGEMEMEXTPROC storage=(PFNGLBUFFERSTORAGEMEMEXTPROC)eglGetProcAddress("glBufferStorageMemEXT");
  PFNGLDELETEMEMORYOBJECTSEXTPROC destroy=(PFNGLDELETEMEMORYOBJECTSEXTPROC)eglGetProcAddress("glDeleteMemoryObjectsEXT");
  int result=1;
  GLint count=0;
  glGetIntegerv(GL_NUM_EXTENSIONS,&count);
  int supported=0;
  for(int i=0;i<count;i++)
    if (!strcmp((const char *)glGetStringi(GL_EXTENSIONS,i),"GL_EXT_memory_object_fd")) supported=1;
  if (!supported || !exportRange || !create || !import || !storage || !destroy) {
    snprintf(err,cap,"Shared pipeline needs HIP DMA-BUF export and GL_EXT_memory_object_fd");
    goto done;
  }
  for (int i=0; i<4; ++i) {
    int fd=-1;
    int rc=exportRange(&fd,ptrs[i],bytes,1 /* hipMemRangeHandleTypeDmaBufFd */,0);
    if (rc || fd<0) {
      snprintf(err,cap,"HIP buffer %d export failed (%d)",i,rc);
      goto done;
    }
    GLuint memory=0;
    create(1,&memory);
    if (!memory) {
      close(fd);
      snprintf(err,cap,"GL memory object creation failed");
      goto done;
    }
    import(memory,bytes,GL_HANDLE_TYPE_OPAQUE_FD_EXT,fd);
    GLenum status=glGetError();
    if (status==GL_NO_ERROR) {
      glBindBuffer(GL_SHADER_STORAGE_BUFFER,f->buf[i]);
      storage(GL_SHADER_STORAGE_BUFFER,bytes,memory,0);
      const unsigned marker=0x53500000u+i;
      glBufferSubData(GL_SHADER_STORAGE_BUFFER,0,4,&marker);
      status=glGetError();
    } else close(fd);
    destroy(1,&memory);
    if (status!=GL_NO_ERROR) {
      snprintf(err,cap,"GL import of HIP image %d failed (0x%x)",i,status);
      goto done;
    }
  }
  glFinish();
  result=0;
done:
  if (lib) dlclose(lib);
  return result;
}

int32_t sculpt_finish_open(SculptGpuPt *pt, const char *source, void **ptrs, int64_t bytes,
                           SculptGpuLedger *ledger,char *err,int cap) {
  sculpt_finish_close(pt,ledger);
  FinishGL *f=calloc(1,sizeof(*f));
  if (!f) { snprintf(err,cap,"Cannot allocate GPU finish state"); return 1; }
  pt->finish=f;
  GLuint trace=pt->program;
  pt->program=0;
  int rc=sculpt_gpu_compile(pt,source,ledger,err,cap);
  f->program=pt->program;
  pt->program=trace;
  if (rc) return rc;
  glGenBuffers(NF,f->buf);
  if (ledger) ledger->buffers_created+=NF;
  return shared_views(f,ptrs,bytes,err,cap);
}

static void finish_buffer(FinishGL *f,int id,int binding,size_t bytes,const void *data) {
  glBindBuffer(GL_SHADER_STORAGE_BUFFER,f->buf[id]);
  if (bytes>f->cap[id]) {
    glBufferData(GL_SHADER_STORAGE_BUFFER,bytes,data,GL_DYNAMIC_DRAW);
    f->cap[id]=bytes;
  } else if (data) glBufferSubData(GL_SHADER_STORAGE_BUFFER,0,bytes,data);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER,binding,f->buf[id]);
}

static void finish_pass(int pass,int band,int w,int h) {
  glUniform2i(0,pass,band);
  glDispatchCompute((w+7)/8,(h+7)/8,1);
  glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT|GL_BUFFER_UPDATE_BARRIER_BIT);
}

static int finish_bindings(SculptGpuPt *pt,char *err,int cap) {
  // Restore resident tree and index bindings before the next refit dispatch.
  for (int i=0;i<SCULPT_GPU_MAX_SSBOS;i++)
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER,i,pt->ssbos[i]);
  GLenum status=glGetError();
  if (status==GL_NO_ERROR) return 0;
  snprintf(err,cap,"GPU finishing error 0x%x",status);
  return 1;
}

static void copy_words(GLuint from,GLuint to,size_t bytes) {
  glBindBuffer(GL_COPY_READ_BUFFER,from);
  glBindBuffer(GL_COPY_WRITE_BUFFER,to);
  glCopyBufferSubData(GL_COPY_READ_BUFFER,GL_COPY_WRITE_BUFFER,0,0,bytes);
}

/* Add one traced shutter slice to the exposure. The last call leaves the mean
 * colour, albedo and normal in the shared images, and the middle slice's depth
 * and labels in 8 and 9, exactly where a single exposure would have them. */
int32_t sculpt_finish_gather(SculptGpuPt *pt,const char *source,int64_t pixels,int slice,int slices,int middle,
                             SculptGpuLedger *ledger,char *err,int cap) {
  FinishGL *f=pt->finish;
  if (!f || slice<0 || slice>=slices) { snprintf(err,cap,"No open exposure"); return 1; }
  if (!f->gather) {
    GLuint trace=pt->program;
    pt->program=0;
    int rc=sculpt_gpu_compile(pt,source,ledger,err,cap);
    f->gather=pt->program;
    pt->program=trace;
    if (rc) return rc;
  }
  const size_t n=pixels;
  const int last=slice==slices-1;
  glMemoryBarrier(GL_ALL_BARRIER_BITS);
  glUseProgram(f->gather);
  finish_buffer(f,SUM,0,n*48,NULL);
  for (int i=0;i<3;i++) glBindBufferBase(GL_SHADER_STORAGE_BUFFER,5+i,f->buf[i]);
  const int64_t most=65535ll*128;
  for (int64_t first=0;first<pixels;first+=most) {
    int64_t count=pixels-first<most?pixels-first:most;
    glUniform4i(0,(int)pixels,(int)first,slice,slices);
    glDispatchCompute((GLuint)((count+127)/128),1,1);
  }
  glMemoryBarrier(GL_ALL_BARRIER_BITS);
  if (slice==middle && !last) for (int i=0;i<2;i++) {
    glBindBuffer(GL_COPY_WRITE_BUFFER,f->buf[KEEP_Z+i]);
    if (f->cap[KEEP_Z+i]<n*4) {
      glBufferData(GL_COPY_WRITE_BUFFER,n*4,NULL,GL_DYNAMIC_COPY);
      f->cap[KEEP_Z+i]=n*4;
    }
    copy_words(pt->ssbos[8+i],f->buf[KEEP_Z+i],n*4);
  }
  if (!last) return finish_bindings(pt,err,cap);
  if (slice!=middle) for (int i=0;i<2;i++) copy_words(f->buf[KEEP_Z+i],pt->ssbos[8+i],n*4);
  // The filter reads these images through HIP, outside the GL queue.
  glFinish();
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER,0,pt->ssbos[0]);
  GLenum status=glGetError();
  if (status==GL_NO_ERROR) return 0;
  snprintf(err,cap,"Shutter exposure error 0x%x",status);
  return 1;
}

static void film_passes(FinishGL *f,int w,int h,int glow,int packed) {
  const int a=(w+3)/4,b=(h+3)/4;
  if (glow) {
    finish_pass(2,0,a,b);
    for(int band=0;band<3;band++) {
      finish_pass(3,band,a,b);
      finish_pass(4,band,a,b);
      finish_pass(5,band,w,h);
    }
  }
  finish_pass(6,0,w,h);
  // History is complete and no host ID pass was requested. Reuse the
  // resolved ID scratch for three packed words per four display pixels.
  if (packed) finish_pass(7,0,(w+3)/4,h);
}

static int film_result(SculptGpuPt *pt,int packed,uint64_t bytes,void *result,double *ms) {
  FinishGL *f=pt->finish;
  if (pt->timer_query) {
    GLuint64 ns=0;
    glEndQuery(GL_TIME_ELAPSED);
    glGetQueryObjectui64v(pt->timer_query,GL_QUERY_RESULT,&ns);
    *ms=ns/1e6;
  }
  pt_fetch(pt,f->buf[packed?RESOLVED_ID:COLOR],bytes,result);
  unsigned invalid=0;
  glBindBuffer(GL_SHADER_STORAGE_BUFFER,f->buf[SETTINGS]);
  glGetBufferSubData(GL_SHADER_STORAGE_BUFFER,24,4,&invalid);
  return invalid!=0;
}

/* Finish a linear picture the host has drawn on, after sculpt_finish_read with
 * film=0. Only the rows it changed travel back. */
int32_t sculpt_finish_paint(SculptGpuPt *pt,int w,int h,int glow,int film,const float *linear,
                            int first,int rows,void *result,uint64_t bytes,double *ms,char *err,int cap) {
  FinishGL *f=pt->finish;
  const size_t n=(size_t)w*h,row=(size_t)w*16;
  const int packed=film==2;
  if (!f || !film || !result || bytes!=n*(packed?3:16) || first<0 || rows<0 || first+rows>h) {
    snprintf(err,cap,"Invalid painted picture");
    return 1;
  }
  glUseProgram(f->program);
  if (rows) {
    glBindBuffer(GL_SHADER_STORAGE_BUFFER,f->buf[COLOR]);
    glBufferSubData(GL_SHADER_STORAGE_BUFFER,first*row,rows*row,linear+(size_t)first*w*4);
  }
  const size_t blur=glow?(size_t)((w+3)/4)*((h+3)/4)*16:16;
  finish_buffer(f,SETTINGS,0,16,NULL);
  finish_buffer(f,LOW,10,blur,NULL);
  finish_buffer(f,TMP,11,blur,NULL);
  if (packed) finish_buffer(f,RESOLVED_ID,13,n*4,NULL);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER,4,f->buf[COLOR]);
  glMemoryBarrier(GL_ALL_BARRIER_BITS);
  if (pt->timer_query) glBeginQuery(GL_TIME_ELAPSED,pt->timer_query);
  film_passes(f,w,h,glow,packed);
  int invalid=film_result(pt,packed,bytes,result,ms);
  if (finish_bindings(pt,err,cap)) return 1;
  if (invalid) { snprintf(err,cap,"Nonfinite overlay"); return 1; }
  return 0;
}

int32_t sculpt_finish_read(SculptGpuPt *pt, int w,int h,void *settings,int size,void *poses,int length,
                          int scale,int feedback,int glow,int film,float *linear,void *result,uint64_t bytes,double *ms,char *err,int cap) {
  FinishGL *f=pt->finish;
  const int a=(w+3)/4,b=(h+3)/4;
  const size_t n=(size_t)w*h;
  // Validate the output contract before dispatch. A stale float-only
  // bridge must never be allowed to write into a three-byte pixel array.
  const int packed=(film==2);
  if (!result || bytes!=n*(packed?3:16)) {
    snprintf(err,cap,"Invalid film readback size");
    return 1;
  }
  glUseProgram(f->program);
  finish_buffer(f,SETTINGS,0,size,settings);
  finish_buffer(f,MOTION,1,length,poses);
  const size_t history=n*scale*scale*48;
  finish_buffer(f,PREV,2,history,NULL);
  finish_buffer(f,NEXT,3,history,NULL);
  if (scale==2) finish_buffer(f,RESOLVED_Z,12,n*4,NULL);
  if (scale==2 || packed) finish_buffer(f,RESOLVED_ID,13,n*4,NULL);
  // Pass zero records one vec4 per tracer workgroup. Bloom reuses the
  // binding later, with separate storage so next frame can read the map.
  if (feedback && f->rayMap) glBindBufferBase(GL_SHADER_STORAGE_BUFFER,10,f->rayMap);
  else if (feedback) finish_buffer(f,UNCERTAINTY,10,((w*scale+3)/4)*((h*scale+7)/8)*16,NULL);
  else finish_buffer(f,LOW,10,glow?a*b*16:16,NULL);
  finish_buffer(f,TMP,11,glow?a*b*16:16,NULL);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER,4,f->buf[COLOR]);
  glBindBufferBase(GL_SHADER_STORAGE_BUFFER,5,f->buf[CLEAN]);
  // 6..9 still hold the current exposure's albedo, normal, depth and IDs.
  glMemoryBarrier(GL_ALL_BARRIER_BITS);
  if (pt->timer_query) glBeginQuery(GL_TIME_ELAPSED,pt->timer_query);
  finish_pass(0,0,w*scale,h*scale);
  if (feedback && glow) finish_buffer(f,LOW,10,a*b*16,NULL);
  finish_pass(1,0,w,h);
  if (scale==2 && !packed) {
    // Only delivery-size passes leave the card. History has its own full
    // resolution depth and IDs for reprojection on the next exposure.
    for (int i=0;i<2;i++) {
      glBindBuffer(GL_COPY_READ_BUFFER,f->buf[RESOLVED_Z+i]);
      glBindBuffer(GL_COPY_WRITE_BUFFER,pt->ssbos[8+i]);
      glCopyBufferSubData(GL_COPY_READ_BUFFER,GL_COPY_WRITE_BUFFER,0,0,n*4);
    }
  }
  if (linear) {
    pt_fetch(pt,f->buf[COLOR],n*16,linear);
  }
  if (film) film_passes(f,w,h,glow,packed);
  int invalid=film_result(pt,packed,bytes,result,ms);
  GLuint swap=f->buf[PREV]; f->buf[PREV]=f->buf[NEXT]; f->buf[NEXT]=swap;
  if (finish_bindings(pt,err,cap)) return 1;
  if (invalid) { snprintf(err,cap,"Nonfinite HIP output"); return 1; }
  return 0;
}
