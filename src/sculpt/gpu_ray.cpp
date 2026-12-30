// Optional Vulkan ray queries for the resident Sculpt renderer.
// GL still owns geometry generation and the HIP film bridge. The buffers
// shared here are GPU-local, with explicit handoff at each API boundary.
#define GL_GLEXT_PROTOTYPES 1
#include "gpu_pt.h"
#include "gpu_shader_cache.hpp"
#include <chrono>
#include <vulkan/vulkan.h>
#include <shaderc/shaderc.hpp>
#include <GL/gl.h>
#include <GL/glext.h>
#include <EGL/egl.h>
#include <algorithm>
#include <array>
#include <cstdio>
#include <cstring>
#include <stdexcept>
#include <string>
#include <vector>
#include <unistd.h>
#include <dlfcn.h>

extern "C" void sculpt_gpu_ray_finish(SculptGpuPt*,GLuint);
struct Batch { uint32_t first,count,strands,dirty,opaque; };
namespace {
void require(bool ok,const char *reason) {
  if (!ok) throw std::runtime_error(reason);
}
#define VK(call) do { auto r_=(call); if(r_!=VK_SUCCESS) throw std::runtime_error(\
  std::string(#call)+" failed ("+std::to_string(r_)+")"); } while(0)

struct Buffer {
  VkBuffer buf{};
  VkDeviceMemory memory{};
  VkDeviceSize size{};
  VkDeviceAddress address{};
  GLuint gl{};
};
struct Tree {
  Buffer storage;
  VkAccelerationStructureKHR handle{};
  VkDeviceAddress address{};
  uint32_t first{},count{},strands{},opaque{},updates{};
};
struct Context {
  VkInstance instance{};
  VkPhysicalDevice gpu{};
  VkDevice device{};
  VkQueue queue{};
  uint32_t family{};
  VkPhysicalDeviceMemoryProperties memory{};
  VkCommandPool pool{};
  VkCommandBuffer cmd{};
  std::vector<VkCommandBuffer> cmds; // One per group of bands, reused every frame.
  VkQueryPool timer{};
  float tick{};
  uint32_t align{};
  VkDescriptorSetLayout bindings{};
  VkDescriptorPool descriptors{};
  VkDescriptorSet set{};
  VkPipelineLayout layout{};
  uint32_t queryCount=4,queryCapacity=4;
  VkPipeline trace{},pack{},classify{},primary{},lighting{};
  uint32_t shaderHits{},shaderCompiles{};
  double shaderMs{};
  std::string shader;
  Buffer slots[14]{},paths{},scratch{},instances{};
  Buffer images[3]{};
  bool shared=false;
  // Temporarily replace GL views. GL's original allocations and ledger
  // remain owned by SculptGpuPt, including the refit scratch in 5..7.
  GLuint saved[14]{};
  int64_t caps[14]{};
  bool attached[14]{};
  void attach(SculptGpuPt *pt,int i) {
    if(!attached[i]) {
      saved[i]=pt->ssbos[i];caps[i]=pt->ssbo_caps[i];attached[i]=true;
    }
    pt->ssbos[i]=slots[i].gl;pt->ssbo_caps[i]=slots[i].size;
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER,i,slots[i].gl);
  }
  void detach(SculptGpuPt *pt,int i) {
    if(!attached[i]) return;
    pt->ssbos[i]=saved[i];pt->ssbo_caps[i]=caps[i];attached[i]=false;
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER,i,saved[i]);
  }
  Buffer &binding(int i) {
    return shared && i>=5 && i<=7 ? images[i-5] : slots[i];
  }
  std::vector<Tree> bottom;
  Tree top;
  bool ready=false,compact=false;
  PFN_vkCreateAccelerationStructureKHR createAS{};
  PFN_vkGetAccelerationStructureBuildSizesKHR sizesAS{};
  PFN_vkGetAccelerationStructureDeviceAddressKHR addressAS{};
  PFN_vkDestroyAccelerationStructureKHR destroyAS{};
  PFN_vkCmdBuildAccelerationStructuresKHR buildAS{};
  PFN_vkGetMemoryFdKHR exportFd{};

  void open(bool wavefront) {
    auto getUUID=(PFNGLGETUNSIGNEDBYTEI_VEXTPROC)eglGetProcAddress("glGetUnsignedBytei_vEXT");
    require(getUUID,"GL device UUID unavailable");
    GLubyte uuid[VK_UUID_SIZE]{};
    getUUID(GL_DEVICE_UUID_EXT,0,uuid);
    require(glGetError()==GL_NO_ERROR,"Cannot match GL device to Vulkan");
    VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
    app.apiVersion=VK_API_VERSION_1_2;
    VkInstanceCreateInfo ci{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    ci.pApplicationInfo=&app;
    VK(vkCreateInstance(&ci,nullptr,&instance));
    uint32_t count=0;
    VK(vkEnumeratePhysicalDevices(instance,&count,nullptr));
    std::vector<VkPhysicalDevice> cards(count);
    VK(vkEnumeratePhysicalDevices(instance,&count,cards.data()));
    for(auto card:cards) {
      VkPhysicalDeviceAccelerationStructurePropertiesKHR props{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ACCELERATION_STRUCTURE_PROPERTIES_KHR};
      VkPhysicalDeviceIDProperties id{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ID_PROPERTIES,&props};
      VkPhysicalDeviceProperties2 p{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2,&id};
      vkGetPhysicalDeviceProperties2(card,&p);
      if (p.properties.deviceType!=VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ||
          memcmp(uuid,id.deviceUUID,sizeof uuid)) continue;
      gpu=card;
      tick=p.properties.limits.timestampPeriod;
      align=props.minAccelerationStructureScratchOffsetAlignment;
      break;
    }
    require(gpu && align,"No matching discrete Vulkan acceleration device");
    vkGetPhysicalDeviceMemoryProperties(gpu,&memory);
    vkGetPhysicalDeviceQueueFamilyProperties(gpu,&count,nullptr);
    std::vector<VkQueueFamilyProperties> queues(count);
    vkGetPhysicalDeviceQueueFamilyProperties(gpu,&count,queues.data());
    for(family=0;family<count;family++)
      if ((queues[family].queueFlags&VK_QUEUE_COMPUTE_BIT) && queues[family].timestampValidBits) break;
    require(family<count,"No Vulkan compute queue with timestamps");
    float priority=1;
    VkDeviceQueueCreateInfo q{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
    q.queueFamilyIndex=family; q.queueCount=1; q.pQueuePriorities=&priority;
    VkPhysicalDeviceBufferDeviceAddressFeatures addr{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_BUFFER_DEVICE_ADDRESS_FEATURES};
    addr.bufferDeviceAddress=true;
    VkPhysicalDeviceAccelerationStructureFeaturesKHR accel{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ACCELERATION_STRUCTURE_FEATURES_KHR,&addr};
    accel.accelerationStructure=true;
    VkPhysicalDeviceRayQueryFeaturesKHR ray{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_RAY_QUERY_FEATURES_KHR,&accel};
    ray.rayQuery=true;
    const char *ext[]={"VK_KHR_acceleration_structure","VK_KHR_ray_query",
                       "VK_KHR_deferred_host_operations","VK_KHR_external_memory_fd",
                       "VK_EXT_external_memory_dma_buf"};
    VkDeviceCreateInfo info{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,&ray};
    info.queueCreateInfoCount=1;info.pQueueCreateInfos=&q;
    info.enabledExtensionCount=5;info.ppEnabledExtensionNames=ext;
    VK(vkCreateDevice(gpu,&info,nullptr,&device));
    vkGetDeviceQueue(device,family,0,&queue);
#define LOAD(field,fn) field=(PFN_##fn)vkGetDeviceProcAddr(device,#fn); require(field,#fn " unavailable")
    LOAD(createAS,vkCreateAccelerationStructureKHR);
    LOAD(destroyAS,vkDestroyAccelerationStructureKHR);
    LOAD(sizesAS,vkGetAccelerationStructureBuildSizesKHR);
    LOAD(addressAS,vkGetAccelerationStructureDeviceAddressKHR);
    LOAD(buildAS,vkCmdBuildAccelerationStructuresKHR);
    LOAD(exportFd,vkGetMemoryFdKHR);
#undef LOAD
    VkCommandPoolCreateInfo cp{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    cp.queueFamilyIndex=family;
    VK(vkCreateCommandPool(device,&cp,nullptr,&pool));
    VkCommandBufferAllocateInfo ca{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    ca.commandPool=pool; ca.commandBufferCount=1;
    VK(vkAllocateCommandBuffers(device,&ca,&cmd));
    VkQueryPoolCreateInfo qt{VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO};
    qt.queryType=VK_QUERY_TYPE_TIMESTAMP;qt.queryCount=4;
    VK(vkCreateQueryPool(device,&qt,nullptr,&timer));
    const uint32_t countBindings=wavefront?16:15;
    VkDescriptorSetLayoutBinding lanes[16]{};
    for(uint32_t i=0;i<countBindings;++i)
      lanes[i]={i,i==14?VK_DESCRIPTOR_TYPE_ACCELERATION_STRUCTURE_KHR:VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,
                1,VK_SHADER_STAGE_COMPUTE_BIT,nullptr};
    VkDescriptorSetLayoutCreateInfo dl{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
    dl.bindingCount=countBindings;dl.pBindings=lanes;
    VK(vkCreateDescriptorSetLayout(device,&dl,nullptr,&bindings));
    VkPushConstantRange pc{VK_SHADER_STAGE_COMPUTE_BIT,0,8};
    VkPipelineLayoutCreateInfo pl{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    pl.setLayoutCount=1;pl.pSetLayouts=&bindings;pl.pushConstantRangeCount=1;pl.pPushConstantRanges=&pc;
    VK(vkCreatePipelineLayout(device,&pl,nullptr,&layout));
    VkDescriptorPoolSize sizes[]={{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,countBindings-1},{VK_DESCRIPTOR_TYPE_ACCELERATION_STRUCTURE_KHR,1}};
    VkDescriptorPoolCreateInfo dp{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
    dp.maxSets=1;dp.poolSizeCount=2;dp.pPoolSizes=sizes;
    VK(vkCreateDescriptorPool(device,&dp,nullptr,&descriptors));
    VkDescriptorSetAllocateInfo ds{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
    ds.descriptorPool=descriptors;ds.descriptorSetCount=1;ds.pSetLayouts=&bindings;
    VK(vkAllocateDescriptorSets(device,&ds,&set));
  }

  void release(Buffer &b) {
    if(b.gl) glDeleteBuffers(1,&b.gl);
    vkDestroyBuffer(device,b.buf,nullptr);
    vkFreeMemory(device,b.memory,nullptr);
    b={};
  }
  void release(Tree &t) {
    if(t.handle) destroyAS(device,t.handle,nullptr);
    release(t.storage);t={};
  }
  ~Context() {
    if(device) {
      vkDeviceWaitIdle(device);
      release(top);
      for(auto &t:bottom) release(t);
      for(auto &b:slots) release(b);
      for(auto &b:images) release(b);
      release(scratch);release(instances);release(paths);
      vkDestroyPipeline(device,primary,nullptr);
      vkDestroyPipeline(device,lighting,nullptr);
      vkDestroyPipeline(device,trace,nullptr);
      vkDestroyPipeline(device,pack,nullptr);
      vkDestroyPipeline(device,classify,nullptr);
      vkDestroyPipelineLayout(device,layout,nullptr);
      vkDestroyDescriptorPool(device,descriptors,nullptr);
      vkDestroyDescriptorSetLayout(device,bindings,nullptr);
      vkDestroyCommandPool(device,pool,nullptr);
      vkDestroyQueryPool(device,timer,nullptr);
      vkDestroyDevice(device,nullptr);
    }
    vkDestroyInstance(instance,nullptr);
  }

  void bridge(Buffer &b,VkDeviceSize bytes) {
    auto create=(PFNGLCREATEMEMORYOBJECTSEXTPROC)eglGetProcAddress("glCreateMemoryObjectsEXT");
    auto importFd=(PFNGLIMPORTMEMORYFDEXTPROC)eglGetProcAddress("glImportMemoryFdEXT");
    auto storage=(PFNGLBUFFERSTORAGEMEMEXTPROC)eglGetProcAddress("glBufferStorageMemEXT");
    auto destroy=(PFNGLDELETEMEMORYOBJECTSEXTPROC)eglGetProcAddress("glDeleteMemoryObjectsEXT");
    require(create && importFd && storage && destroy,"GL external memory bridge unavailable");
    VkMemoryGetFdInfoKHR fi{VK_STRUCTURE_TYPE_MEMORY_GET_FD_INFO_KHR};
    fi.memory=b.memory;fi.handleType=VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;
    int fd=-1;
    VK(exportFd(device,&fi,&fd));
    GLuint name=0;
    create(1,&name);
    if(!name) {close(fd);throw std::runtime_error("GL memory object failed");}
    importFd(name,bytes,GL_HANDLE_TYPE_OPAQUE_FD_EXT,fd);
    if(glGetError()!=GL_NO_ERROR) {
      close(fd);destroy(1,&name);throw std::runtime_error("GL external memory import failed");
    }
    glGenBuffers(1,&b.gl);
    glBindBuffer(GL_COPY_WRITE_BUFFER,b.gl);
    storage(GL_COPY_WRITE_BUFFER,b.size,name,0);
    destroy(1,&name);
    require(glGetError()==GL_NO_ERROR,"Vulkan to GL buffer import failed");
  }

  void reserve(Buffer &b,VkDeviceSize bytes,VkBufferUsageFlags usage,bool shared=false) {
    if(b.size>=bytes && b.buf) return;
    release(b);
    VkExternalMemoryBufferCreateInfo external{VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_BUFFER_CREATE_INFO};
    external.handleTypes=VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;
    VkBufferCreateInfo bi{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,shared?&external:nullptr};
    bi.size=std::max<VkDeviceSize>(bytes,16);
    bi.usage=usage|VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT;
    VK(vkCreateBuffer(device,&bi,nullptr,&b.buf));
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(device,b.buf,&req);
    VkExportMemoryAllocateInfo ex{VK_STRUCTURE_TYPE_EXPORT_MEMORY_ALLOCATE_INFO};
    ex.handleTypes=external.handleTypes;
    VkMemoryAllocateFlagsInfo flags{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO,shared?&ex:nullptr};
    flags.flags=VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT;
    VkMemoryAllocateInfo alloc{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,&flags};
    alloc.allocationSize=req.size;
    uint32_t i=0;
    for(;i<memory.memoryTypeCount;i++)
      if ((req.memoryTypeBits&(1u<<i)) && (memory.memoryTypes[i].propertyFlags&VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)) break;
    require(i<memory.memoryTypeCount,"Device-local ray buffer unavailable");
    alloc.memoryTypeIndex=i;
    VK(vkAllocateMemory(device,&alloc,nullptr,&b.memory));
    VK(vkBindBufferMemory(device,b.buf,b.memory,0));
    VkBufferDeviceAddressInfo ad{VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO};
    ad.buffer=b.buf;
    b.address=vkGetBufferDeviceAddress(device,&ad);
    b.size=bi.size;
    if(shared) bridge(b,req.size);
  }

  // OIDN allocates the images. Import the same allocation as GL, once
  // per resolution. Vulkan consumes the fd only on successful allocation.
  void importImage(Buffer &b,void *ptr,VkDeviceSize bytes) {
    release(b);
    const auto kind=VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT;
    VkExternalMemoryBufferCreateInfo ext{VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_BUFFER_CREATE_INFO};
    ext.handleTypes=kind;
    VkBufferCreateInfo bi{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,&ext};
    bi.size=bytes;bi.usage=VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;
    VK(vkCreateBuffer(device,&bi,nullptr,&b.buf));
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(device,b.buf,&req);
    require(req.size<=bytes,"HIP allocation does not cover Vulkan buffer");
    auto props=(PFN_vkGetMemoryFdPropertiesKHR)vkGetDeviceProcAddr(device,"vkGetMemoryFdPropertiesKHR");
    require(props,"Vulkan DMA-BUF import unavailable");
    void *lib=dlopen("libamdhip64.so",RTLD_LOCAL|RTLD_LAZY);
    using Export=int(*)(void*,void*,size_t,int,unsigned long long);
    auto fn=lib?(Export)dlsym(lib,"hipMemGetHandleForAddressRange"):nullptr;
    int fd=-1;
    int rc=fn?fn(&fd,ptr,bytes,1,0):-1;
    if(lib) dlclose(lib);
    require(rc==0 && fd>=0,"HIP image export failed");
    VkMemoryFdPropertiesKHR fdProps{VK_STRUCTURE_TYPE_MEMORY_FD_PROPERTIES_KHR};
    auto status=props(device,kind,fd,&fdProps);
    auto compatible=fdProps.memoryTypeBits & req.memoryTypeBits;
    if(status!=VK_SUCCESS || !compatible) {
      close(fd);throw std::runtime_error("No matching HIP/Vulkan memory type");
    }
    VkImportMemoryFdInfoKHR imp{VK_STRUCTURE_TYPE_IMPORT_MEMORY_FD_INFO_KHR};
    imp.fd=fd;imp.handleType=kind;
    VkMemoryAllocateInfo alloc{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,&imp};
    alloc.allocationSize=bytes;alloc.memoryTypeIndex=__builtin_ctz(compatible);
    status=vkAllocateMemory(device,&alloc,nullptr,&b.memory);
    if(status!=VK_SUCCESS) close(fd);
    VK(status);
    VK(vkBindBufferMemory(device,b.buf,b.memory,0));
    b.size=bytes;
  }

  void begin(SculptGpuPt *pt,const uint64_t *sizes) {
    for(int i=5;i<=7;i++) detach(pt,i);
    for(int i:{0,2,3,4,8,9,10,11,12,13}) {
      reserve(slots[i],sizes[i],VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,true);
      if(i!=12) attach(pt,i);
    }
    require(glGetError()==GL_NO_ERROR,"Failed to bind shared ray buffers");
  }

  std::vector<uint32_t> optimize(const char *source) {
    shaderc::Compiler compiler;
    shaderc::CompileOptions opts;
    opts.SetTargetEnvironment(shaderc_target_env_vulkan,shaderc_env_version_vulkan_1_2);
    // Optimize the generated SPIR-V before driver register allocation.
    // In particular, inlined ray paths otherwise spill large material and
    // hit records to scratch. Keep the same precision and sampling policy.
    opts.SetOptimizationLevel(shaderc_optimization_level_performance);
    auto code=compiler.CompileGlslToSpv(source,shaderc_compute_shader,"sculpt.comp",opts);
    if(code.GetCompilationStatus()!=shaderc_compilation_status_success)
      throw std::runtime_error(code.GetErrorMessage());
    return {code.cbegin(),code.cend()};
  }

  VkPipeline compile(const char *source) {
    sculpt::ShaderCache cache(source);
    std::vector<uint32_t> code;
    const bool cached=cache.load(code);
    if(cached) ++shaderHits;
    else {code=optimize(source);++shaderCompiles;}
    VkShaderModuleCreateInfo m{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
    m.pCode=code.data();m.codeSize=code.size()*sizeof(uint32_t);
    VkShaderModule module;
    VK(vkCreateShaderModule(device,&m,nullptr,&module));
    VkComputePipelineCreateInfo pi{VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};
    pi.stage.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    pi.stage.stage=VK_SHADER_STAGE_COMPUTE_BIT;pi.stage.module=module;pi.stage.pName="main";pi.layout=layout;
    VkPipeline pipeline{};
    auto status=vkCreateComputePipelines(device,VK_NULL_HANDLE,1,&pi,nullptr,&pipeline);
    vkDestroyShaderModule(device,module,nullptr);
    VK(status);
    if(!cached) cache.save(code);
    return pipeline;
  }

  struct Build {
    VkAccelerationStructureGeometryKHR geometry{VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_KHR};
    VkAccelerationStructureBuildGeometryInfoKHR info{VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_GEOMETRY_INFO_KHR};
    VkAccelerationStructureBuildRangeInfoKHR range{};
  };

  VkDeviceSize prepare(Tree &t,Build &b,const Batch *group,uint32_t count) {
    auto &g=b.geometry;
    auto &info=b.info;
    info.geometryCount=1; info.pGeometries=&g;
    info.type=group?VK_ACCELERATION_STRUCTURE_TYPE_BOTTOM_LEVEL_KHR:VK_ACCELERATION_STRUCTURE_TYPE_TOP_LEVEL_KHR;
    // Keep PREFER_FAST_TRACE without ALLOW_UPDATE so RADV uses its high-quality PLOC BVH builder.
    info.flags=VK_BUILD_ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT_KHR;
    info.mode=VK_BUILD_ACCELERATION_STRUCTURE_MODE_BUILD_KHR;
    info.srcAccelerationStructure=VK_NULL_HANDLE;
    b.range.primitiveCount=count;
    if(!group) {
      g.geometryType=VK_GEOMETRY_TYPE_INSTANCES_KHR;
      g.flags=0;
      auto &in=g.geometry.instances;
      in.sType=VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_INSTANCES_DATA_KHR;
      in.data.deviceAddress=instances.address;
    } else if(group->strands) {
      g.geometryType=VK_GEOMETRY_TYPE_AABBS_KHR;
      g.flags=group->opaque ? VK_GEOMETRY_OPAQUE_BIT_KHR : VK_GEOMETRY_NO_DUPLICATE_ANY_HIT_INVOCATION_BIT_KHR;
      auto &box=g.geometry.aabbs;
      box.sType=VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_AABBS_DATA_KHR;
      box.data.deviceAddress=slots[1].address+48ull*group->first;box.stride=48;
    } else {
      g.geometryType=VK_GEOMETRY_TYPE_TRIANGLES_KHR;
      g.flags=group->opaque ? VK_GEOMETRY_OPAQUE_BIT_KHR : VK_GEOMETRY_NO_DUPLICATE_ANY_HIT_INVOCATION_BIT_KHR;
      auto &tri=g.geometry.triangles;
      tri.sType=VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_TRIANGLES_DATA_KHR;
      tri.vertexFormat=VK_FORMAT_R32G32B32_SFLOAT;
      tri.vertexData.deviceAddress=slots[1].address+48ull*group->first;
      tri.vertexStride=16;tri.maxVertex=count*3-1;tri.indexType=VK_INDEX_TYPE_NONE_KHR;
    }
    VkAccelerationStructureBuildSizesInfoKHR size{VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_SIZES_INFO_KHR};
    sizesAS(device,VK_ACCELERATION_STRUCTURE_BUILD_TYPE_DEVICE_KHR,&info,&count,&size);
    if(!t.handle || t.storage.size<size.accelerationStructureSize) {
      release(t);
      reserve(t.storage,size.accelerationStructureSize,VK_BUFFER_USAGE_ACCELERATION_STRUCTURE_STORAGE_BIT_KHR);
      VkAccelerationStructureCreateInfoKHR create{VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_CREATE_INFO_KHR};
      create.buffer=t.storage.buf;create.size=t.storage.size;create.type=info.type;
      VK(createAS(device,&create,nullptr,&t.handle));
      VkAccelerationStructureDeviceAddressInfoKHR address{VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_DEVICE_ADDRESS_INFO_KHR};
      address.accelerationStructure=t.handle;
      t.address=addressAS(device,&address);
    }
    info.dstAccelerationStructure=t.handle;
    return (size.buildScratchSize+align-1)/align*align;
  }

  void barrier() {
    VkMemoryBarrier b{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
    b.srcAccessMask=VK_ACCESS_MEMORY_WRITE_BIT;
    b.dstAccessMask=VK_ACCESS_MEMORY_READ_BIT|VK_ACCESS_MEMORY_WRITE_BIT;
    vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                         0,1,&b,0,nullptr,0,nullptr);
  }

  void handoff(bool acquire) {
    VkBufferMemoryBarrier transfers[14]{};
    unsigned count=0;
    for(int i=0;i<14;i++) {
      auto &s=binding(i);
      if(i==1) continue; // Vulkan-private pack buffer
      auto &b=transfers[count++];
      b.sType=VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
      b.buffer=s.buf;b.size=VK_WHOLE_SIZE;
      b.srcQueueFamilyIndex=acquire?VK_QUEUE_FAMILY_EXTERNAL:family;
      b.dstQueueFamilyIndex=acquire?family:VK_QUEUE_FAMILY_EXTERNAL;
      if(acquire) b.dstAccessMask=VK_ACCESS_MEMORY_READ_BIT|VK_ACCESS_MEMORY_WRITE_BIT;
      else b.srcAccessMask=VK_ACCESS_MEMORY_WRITE_BIT|VK_ACCESS_MEMORY_READ_BIT;
    }
    vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                         0,0,nullptr,count,transfers,0,nullptr);
  }

  void describe(bool split) {
    VkWriteDescriptorSet writes[16]{};
    VkDescriptorBufferInfo data[16]{};
    VkWriteDescriptorSetAccelerationStructureKHR as{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET_ACCELERATION_STRUCTURE_KHR};
    as.accelerationStructureCount=1;as.pAccelerationStructures=&top.handle;
    const unsigned count=split?16:15;
    for(unsigned i=0;i<count;i++) {
      auto &w=writes[i];
      w.sType=VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET; w.dstSet=set;
      w.dstBinding=i;w.descriptorCount=1;
      if(i==14) {w.descriptorType=VK_DESCRIPTOR_TYPE_ACCELERATION_STRUCTURE_KHR;w.pNext=&as;}
      else {
        data[i]={i==15 ? paths.buf : binding(i).buf,0,VK_WHOLE_SIZE};
        w.descriptorType=VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;w.pBufferInfo=&data[i];
      }
    }
    vkUpdateDescriptorSets(device,count,writes,0,nullptr);
  }

  void submit(const char *source,const char *packer,const Batch *groups,uint32_t n,
              uint32_t gx,uint32_t gy,uint32_t rows,bool cold,bool queued,uint32_t splitSamples) {
    bool split=splitSamples!=0;
    shaderHits=shaderCompiles=0;
    auto start=std::chrono::steady_clock::now();
    if(!pack) pack=compile(packer);
    if(source!=shader || queued!=bool(classify) || split!=bool(primary)) {
      // All stages are specializations of the same Nim-generated shader.
      auto stage=[&](const char *name,bool wave=false) {
        std::string code=source;
        if(compact && wave)
          code.insert(code.find('\n')+1,"#define WAVE_COMPACT\n");
        code.insert(code.find('\n')+1,std::string("#define ")+name+"\n");
        return compile(code.c_str());
      };
      VkPipeline fresh{},pick{},lens{},light{};
      try {
        if(queued) pick=stage("CLASSIFY_ONLY");
        if(split) {
          lens=stage("SHADE_ONLY\n#define WAVE_SPLIT\n#define WAVE_PRIMARY",true);
          light=stage("SHADE_ONLY\n#define WAVE_SPLIT\n#define WAVE_LIGHT",true);
          fresh=stage("SHADE_ONLY\n#define WAVE_SPLIT\n#define WAVE_CONTINUE",true);
        } else fresh=queued?stage("SHADE_ONLY"):compile(source);
      } catch(...) {
        for(auto pipe:{pick,lens,light}) vkDestroyPipeline(device,pipe,nullptr);
        throw;
      }
      for(auto pipe:{trace,classify,primary,lighting}) vkDestroyPipeline(device,pipe,nullptr);
      trace=fresh;classify=pick;primary=lens;lighting=light;shader=source;
    }
    shaderMs=(shaderHits || shaderCompiles)?
        std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count():0.;
    const bool fullCold=cold || !ready;
    const size_t prevCount=bottom.size();
    ready=false;
    if(n<bottom.size()) {
      for(unsigned i=n;i<bottom.size();i++) release(bottom[i]);
    }
    if(n!=bottom.size()) bottom.resize(n);
    const auto buildInput=VK_BUFFER_USAGE_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT_KHR;
    unsigned total=n?groups[n-1].first+groups[n-1].count:0;
    // The lane queue follows the immutable tile list in the build buffer.
    const auto lanes=32ull*gx*std::min(rows,gy);
    const auto workBytes=4ull*gx*gy+(split && compact ? 4*lanes : 0);
    reserve(slots[1],std::max(48ull*total,workBytes),VK_BUFFER_USAGE_STORAGE_BUFFER_BIT|buildInput);
    // Eight std430 vec4s per invocation, reused across bands and samples.
    if(split) reserve(paths,128*lanes+(compact?16:0),VK_BUFFER_USAGE_STORAGE_BUFFER_BIT |
                       (compact?VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT:0));
    // GL has completed all refit and host writes before queue acquisition.
    glFinish();
    require(glGetError()==GL_NO_ERROR,"GL ray handoff failed");

    VK(vkResetCommandPool(device,pool,0));
    if(cmds.empty()) cmds.push_back(cmd);
    unsigned part=0;
    cmd=cmds[0];
    VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    VK(vkBeginCommandBuffer(cmd,&begin));
    // Capture the three intervals per sample without a CPU wait between
    // kernels. Reuse the pool until a larger capture needs more bands.
    queryCount=4+3*splitSamples*((gy+rows-1)/rows);
    if(queryCount>queryCapacity) {
      VkQueryPoolCreateInfo qt{VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO};
      qt.queryType=VK_QUERY_TYPE_TIMESTAMP;qt.queryCount=queryCount;
      VkQueryPool larger{};
      VK(vkCreateQueryPool(device,&qt,nullptr,&larger));
      vkDestroyQueryPool(device,timer,nullptr);
      timer=larger;queryCapacity=queryCount;
    }
    vkCmdResetQueryPool(cmd,timer,0,queryCount);
    vkCmdWriteTimestamp(cmd,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,timer,0);
    handoff(true);
    reserve(instances,sizeof(VkAccelerationStructureInstanceKHR)*n,buildInput|VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    std::vector<Build> jobs(n+1);
    std::vector<VkAccelerationStructureInstanceKHR> refs(n);
    VkDeviceSize bytes=0;
    std::vector<VkAccelerationStructureBuildGeometryInfoKHR> infos;
    std::vector<const VkAccelerationStructureBuildRangeInfoKHR*> ranges;
    std::vector<uint8_t> dirtyGroup(n,0);
    bool tlasChanged=fullCold || n!=prevCount;
    for(unsigned i=0;i<n;i++) {
      const bool sameShape=!fullCold && i<prevCount && bottom[i].handle &&
                           bottom[i].first==groups[i].first &&
                           bottom[i].count==groups[i].count &&
                           bottom[i].strands==groups[i].strands &&
                           bottom[i].opaque==groups[i].opaque;
      const bool needBuild=fullCold || !sameShape || groups[i].dirty;
      if(needBuild) {
        auto size=prepare(bottom[i],jobs[i],groups+i,groups[i].count);
        jobs[i].info.scratchData.deviceAddress=bytes;
        bytes+=size;
        infos.push_back(jobs[i].info);
        ranges.push_back(&jobs[i].range);
        dirtyGroup[i]=1;
      }
      if(!sameShape) tlasChanged=true;
      bottom[i].first=groups[i].first;
      bottom[i].count=groups[i].count;
      bottom[i].strands=groups[i].strands;
      bottom[i].opaque=groups[i].opaque;
      auto &in=refs[i];
      for(int j=0;j<3;++j) in.transform.matrix[j][j]=1;
      in.instanceCustomIndex=groups[i].first;
      in.mask=groups[i].opaque ? 1u : 2u;
      in.flags=groups[i].opaque ? VK_GEOMETRY_INSTANCE_FORCE_OPAQUE_BIT_KHR
                                : VK_GEOMETRY_INSTANCE_FORCE_NO_OPAQUE_BIT_KHR;
      in.accelerationStructureReference=bottom[i].address;
    }
    bool changed=tlasChanged || !infos.empty();
    if(changed) {
      auto size=prepare(top,jobs[n],nullptr,n);
      reserve(scratch,std::max(bytes,size)+align,VK_BUFFER_USAGE_STORAGE_BUFFER_BIT);
      auto address=(scratch.address+align-1)/align*align;
      for(auto &info:infos) info.scratchData.deviceAddress+=address;
      jobs[n].info.scratchData.deviceAddress=address;
      for(unsigned i=0;i<n;i+=1024)
        vkCmdUpdateBuffer(cmd,instances.buf,64ull*i,64ull*std::min(1024u,n-i),refs.data()+i);
    }
    describe(split);
    vkCmdBindDescriptorSets(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,1,&set,0,nullptr);
    if(changed) {
      if(!infos.empty()) {
        vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,pack);
        for(unsigned i=0;i<n;i++) if(dirtyGroup[i]) {
          for(unsigned j=0;j<groups[i].count;) {
            uint32_t pc[]={groups[i].first+j,std::min(groups[i].count-j,65535u*128)};
            vkCmdPushConstants(cmd,layout,VK_SHADER_STAGE_COMPUTE_BIT,0,sizeof pc,pc);
            vkCmdDispatch(cmd,(pc[1]+127)/128,1,1);
            j+=pc[1];
          }
        }
        barrier();
        buildAS(cmd,infos.size(),infos.data(),ranges.data());
        barrier();
      }
      const auto *range=&jobs[n].range;
      buildAS(cmd,1,&jobs[n].info,&range);
      barrier();
    }
    vkCmdWriteTimestamp(cmd,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,timer,1);
    if(classify) {
      uint32_t zero=0;
      vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,classify);
      vkCmdPushConstants(cmd,layout,VK_SHADER_STAGE_COMPUTE_BIT,0,4,&zero);
      vkCmdDispatch(cmd,gx,gy,1);
      barrier();
      vkCmdWriteTimestamp(cmd,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,timer,2);
    }
    uint32_t mark=4;
    if(!split) vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,trace);
    // Drivers reset a card whose job runs for about ten seconds, and heavy
    // frames can. Send a few bands at a time. The image does not change.
    constexpr uint32_t bandsPerJob=4;
    uint32_t band=0;
    for(uint32_t row=0;row<gy;row+=rows,++band) {
      if(band && band%bandsPerJob==0) {
        barrier();
        VK(vkEndCommandBuffer(cmd));
        VkSubmitInfo job{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        job.commandBufferCount=1;job.pCommandBuffers=&cmd;
        VK(vkQueueSubmit(queue,1,&job,VK_NULL_HANDLE));
        if(++part==cmds.size()) {
          VkCommandBufferAllocateInfo ca{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
          ca.commandPool=pool;ca.level=VK_COMMAND_BUFFER_LEVEL_PRIMARY;ca.commandBufferCount=1;
          VkCommandBuffer another{};
          VK(vkAllocateCommandBuffers(device,&ca,&another));
          cmds.push_back(another);
        }
        cmd=cmds[part];
        VK(vkBeginCommandBuffer(cmd,&begin));
        vkCmdBindDescriptorSets(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,1,&set,0,nullptr);
        if(!split) vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,trace);
      }
      if(!split) {
        vkCmdPushConstants(cmd,layout,VK_SHADER_STAGE_COMPUTE_BIT,0,4,&row);
        vkCmdDispatch(cmd,gx,std::min(rows,gy-row),1);
        continue;
      }
      for(uint32_t sample=0;sample<splitSamples;sample++) {
        uint32_t pc[]={row,sample};
        vkCmdPushConstants(cmd,layout,VK_SHADER_STAGE_COMPUTE_BIT,0,sizeof pc,pc);
        for(auto pipe:{primary,lighting,trace}) {
          barrier(); // includes scratch reuse on the next sample or band
          vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,pipe);
          if(compact && pipe==trace) vkCmdDispatchIndirect(cmd,paths.buf,0);
          else vkCmdDispatch(cmd,gx,std::min(rows,gy-row),1);
          vkCmdWriteTimestamp(cmd,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,timer,mark++);
        }
      }
    }
    handoff(false);
    vkCmdWriteTimestamp(cmd,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,timer,classify?3:2);
    VK(vkEndCommandBuffer(cmd));
    VkSubmitInfo send{VK_STRUCTURE_TYPE_SUBMIT_INFO};
    send.commandBufferCount=1;send.pCommandBuffers=&cmd;
    VK(vkQueueSubmit(queue,1,&send,VK_NULL_HANDLE));
  }

  void wait(double *ms,double *build,double *pick,double *stages) {
    VK(vkQueueWaitIdle(queue));
    uint64_t ts[4];
    const auto flags=VK_QUERY_RESULT_64_BIT|VK_QUERY_RESULT_WAIT_BIT;
    const unsigned end=classify?3:2;
    VK(vkGetQueryPoolResults(device,timer,0,end+1,sizeof ts,ts,8,flags));
    *build=(ts[1]-ts[0])*double(tick)/1e6;
    *pick=classify?(ts[2]-ts[1])*double(tick)/1e6:0.0;
    *ms=(ts[end]-ts[1])*double(tick)/1e6;
    if(queryCount>4) {
      std::vector<uint64_t> marks(queryCount-4);
      VK(vkGetQueryPoolResults(device,timer,4,queryCount-4,marks.size()*8,marks.data(),8,flags));
      uint64_t last=ts[2];
      for(unsigned k=0;k<marks.size();k++) {
        stages[k%3]+=(marks[k]-last)*double(tick)/1e6;
        last=marks[k];
      }
    }
    ready=true;
  }
};
} // namespace

extern "C" int sculpt_ray_begin(void **state,SculptGpuPt *pt,const uint64_t *sizes,int wavefront,int compact,char *err,int cap) {
  try {
    require(eglMakeCurrent(pt->display,pt->surface,pt->surface,pt->context),"GL context unavailable");
    if(!*state) *state=new Context();
    auto &c=*static_cast<Context*>(*state);
    if(!c.device) {
      c.compact=compact;
      c.open(wavefront);
    }
    c.begin(pt,sizes);
    return 0;
  } catch(const std::exception &e) {snprintf(err,cap,"%s",e.what());return 1;}
}
extern "C" int sculpt_ray_images(void *state,void **ptrs,uint64_t bytes,char *err,int cap) {
  try {
    auto &c=*static_cast<Context*>(state);
    for(int i=0;i<3;i++) {
      if(ptrs) c.importImage(c.images[i],ptrs[i],bytes);
      else c.release(c.images[i]);
    }
    return 0;
  } catch(const std::exception &e) {snprintf(err,cap,"%s",e.what());return 1;}
}
// Query the UUID-matched card only. Missing budget support keeps OIDN defaults.
extern "C" uint64_t sculpt_ray_headroom(void *state) try {
  auto &c=*static_cast<Context*>(state);
  uint32_t count=0;
  if(vkEnumerateDeviceExtensionProperties(c.gpu,nullptr,&count,nullptr)!=VK_SUCCESS) return 0;
  std::vector<VkExtensionProperties> extensions(count);
  if(vkEnumerateDeviceExtensionProperties(c.gpu,nullptr,&count,extensions.data())!=VK_SUCCESS) return 0;
  for(const auto &e:extensions) {
    if(strcmp(e.extensionName,VK_EXT_MEMORY_BUDGET_EXTENSION_NAME)) continue;
    VkPhysicalDeviceMemoryBudgetPropertiesEXT budget{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_BUDGET_PROPERTIES_EXT};
    VkPhysicalDeviceMemoryProperties2 p{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_PROPERTIES_2,&budget};
    vkGetPhysicalDeviceMemoryProperties2(c.gpu,&p);
    uint64_t available=0;
    for(unsigned i=0;i<p.memoryProperties.memoryHeapCount;++i)
      if((p.memoryProperties.memoryHeaps[i].flags&VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) &&
          budget.heapBudget[i]>budget.heapUsage[i])
        available=std::max(available,budget.heapBudget[i]-budget.heapUsage[i]);
    return available;
  }
  return 0;
} catch(const std::exception &) {return 0;}
extern "C" int sculpt_ray_submit(void *state,SculptGpuPt *pt,const char *source,const char *pack,
    const Batch *batches,uint32_t count,uint32_t gx,uint32_t gy,uint32_t rows,
    int shared,int cold,int queued,uint32_t splitSamples,uint64_t imageBytes,char *err,int cap) {
  try {
    auto &c=*static_cast<Context*>(state);
    c.shared=shared;
    if(shared) {
      require(c.images[2].size>=imageBytes,"Missing Vulkan film images");
      sculpt_gpu_ray_finish(pt,c.slots[12].gl);
    } else {
      for(int i=5;i<=7;i++) {
        c.reserve(c.slots[i],imageBytes,VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,true);
        c.attach(pt,i);
      }
    }
    c.submit(source,pack,batches,count,gx,gy,rows,cold,queued,splitSamples);
    return 0;
  } catch(const std::exception &e) {snprintf(err,cap,"%s",e.what());return 1;}
}
extern "C" int sculpt_ray_profile(void *state,double *ms,double *build,double *pick,
    double *setup,double *stages,uint32_t *hits,uint32_t *compiles,char *err,int cap) {
  try {
    auto &c=*static_cast<Context*>(state);
    c.wait(ms,build,pick,stages);
    *setup=c.shaderMs;*hits=c.shaderHits;*compiles=c.shaderCompiles;
    return 0;
  }
  catch(const std::exception &e) {snprintf(err,cap,"%s",e.what());return 1;}
}
extern "C" void sculpt_ray_close(void *state,SculptGpuPt *pt) {
  // The caller may have used another tracer since our last submission.
  eglMakeCurrent(pt->display,pt->surface,pt->surface,pt->context);
  auto *c=static_cast<Context*>(state);
  for(int i=0;i<14;i++) c->detach(pt,i);
  sculpt_gpu_ray_finish(pt,0);
  delete c;
}
