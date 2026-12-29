// Private Linux cache of shaderc output, before Vulkan driver compilation.
// Only the slot uses a hash. Reuse requires a byte-exact source and toolchain
// match. Each key can occupy either slot in a pair.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>
#include <vector>
#include <fcntl.h>
#include <link.h>
#include <sys/stat.h>
#include <unistd.h>

namespace sculpt {
class ShaderCache {
  std::string path, alternate, key;
  static constexpr size_t limit=4*1024*1024;

  static uint64_t checksum(const void *p,size_t n) {
    const auto *bytes=static_cast<const unsigned char*>(p);
    uint64_t h=14695981039346656037ull;
    for(size_t i=0;i<n;i++) h=(h^bytes[i])*1099511628211ull;
    return h;
  }

  static std::string compiler() {
    // Include dynamically linked optimizer upgrades as well as shaderc.
    std::string stamp;
    dl_iterate_phdr([](dl_phdr_info *info,size_t,void *data) {
      auto &out=*static_cast<std::string*>(data);
      const char *file=info->dlpi_name;
      if(!strstr(file,"libshaderc") && !strstr(file,"libSPIRV") &&
         !strstr(file,"libglslang")) return 0;
      struct stat st{};
      if(stat(file,&st)) {out.clear();return 1;}
      out+=std::string(file)+":"+std::to_string(st.st_size)+":"+
           std::to_string(st.st_mtim.tv_sec)+":"+std::to_string(st.st_mtim.tv_nsec)+"\n";
      return 0;
    },&stamp);
    return stamp.find("libshaderc")==std::string::npos ? "" : stamp;
  }

  static std::string directory() {
    const char *custom=getenv("SCULPT_SHADER_CACHE");
    const char *xdg=getenv("XDG_CACHE_HOME");
    const char *home=getenv("HOME");
    std::string root;
    if(custom) {
      if(*custom!='/') return {}; // "off", empty or relative
      root=custom;
    } else if(xdg && *xdg=='/') root=xdg;
    else if(home && *home=='/') root=std::string(home)+"/.cache";
    else return {};
    std::error_code ec;
    std::filesystem::create_directories(root,ec);
    if(ec) return {};
    std::string dir=root+"/sculpt-spirv-v1";
    mkdir(dir.c_str(),0700);
    struct stat st{};
    if(lstat(dir.c_str(),&st) || !S_ISDIR(st.st_mode) || st.st_uid!=geteuid() ||
       (st.st_mode & 0077)) return {};
    return dir;
  }

public:
  explicit ShaderCache(const char *source) {
    static const auto stamp=compiler();
    if(stamp.empty()) return;
    auto dir=directory();
    if(dir.empty()) return;
    key="compute/vulkan1.2/performance/v1\n"+stamp+source;
    if(key.size()>limit) return;
    auto slot=checksum(key.data(),key.size())%256;
    path=dir+"/"+std::to_string(slot)+".bin";
    alternate=dir+"/"+std::to_string(slot^128)+".bin";
  }

  bool load(std::vector<uint32_t> &words) const {
    return !path.empty() && (readSlot(path,words) || readSlot(alternate,words));
  }

private:
  bool readSlot(const std::string &file,std::vector<uint32_t> &words) const {
    int fd=open(file.c_str(),O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if(fd<0) return false;
    struct stat st{};
    uint64_t header[3]{};
    bool ok=!fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_uid==geteuid() &&
        !(st.st_mode & 0077) && read(fd,header,sizeof header)==sizeof header &&
        header[0]==key.size() && header[1]>=20 && header[1]<=limit && header[1]%4==0 &&
        uint64_t(st.st_size)==sizeof header+key.size()+header[1];
    if(ok) {
      std::string saved(key.size(),'\0');
      words.resize(header[1]/4);
      ok=read(fd,saved.data(),saved.size())==ssize_t(saved.size()) && saved==key &&
         read(fd,words.data(),header[1])==ssize_t(header[1]) &&
         words[0]==0x07230203u && checksum(words.data(),header[1])==header[2];
    }
    close(fd);
    return ok;
  }

  const std::string &replacement() const {
    // Preserve old direct-mapped entries and the 256-file bound. A race
    // here can evict an entry, but readers always validate the whole key.
    struct stat a{},b{};
    if(lstat(path.c_str(),&a)) return path;
    if(lstat(alternate.c_str(),&b)) return alternate;
    auto x=a.st_mtim,y=b.st_mtim;
    return x.tv_sec<y.tv_sec || (x.tv_sec==y.tv_sec && x.tv_nsec<=y.tv_nsec) ? path : alternate;
  }

public:
  void save(const std::vector<uint32_t> &words) const {
    size_t bytes=words.size()*4;
    if(path.empty() || bytes>limit) return;
    const auto &file=replacement();
    std::string tmp=file+".XXXXXX";
    int fd=mkstemp(tmp.data());
    if(fd<0) return;
    const uint64_t header[]={key.size(),bytes,checksum(words.data(),bytes)};
    bool ok=write(fd,header,sizeof header)==sizeof header &&
        write(fd,key.data(),key.size())==ssize_t(key.size()) &&
        write(fd,words.data(),bytes)==ssize_t(bytes);
    if(close(fd) || !ok || rename(tmp.c_str(),file.c_str())) unlink(tmp.c_str());
  }
};
} // namespace sculpt
