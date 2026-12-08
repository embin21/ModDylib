#import <Foundation/Foundation.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <string.h>
#import <mach-o/dyld.h>

// 1. Hook ptrace
static int (*orig_ptrace)(int request, int pid, void *addr, int data);
static int hook_ptrace(int request, int pid, void *addr, int data) {
    if (request == 31) return 0;
    return orig_ptrace(request, pid, addr, data);
}

// 2. Hook sysctl
static int (*orig_sysctl)(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (name[0] == 1 && name[1] == 14 && ret == 0) {
        struct kinfo_proc *info = (struct kinfo_proc *)oldp;
        info->kp_proc.p_flag &= ~0x00000800;
    }
    return ret;
}

// 3. Hook dyld (Ẩn tên file)
static const char* (*orig_dyld_get_image_name)(uint32_t image_index);
static const char* hook_dyld_get_image_name(uint32_t image_index) {
    const char* real_name = orig_dyld_get_image_name(image_index);
    if (real_name && (strstr(real_name, "CFLBypass") || strstr(real_name, "Substrate") || strstr(real_name, "ElleKit"))) {
        return "/usr/lib/system/libsystem_kernel.dylib";
    }
    return real_name;
}

// 4. Hook strstr (Chặn quét từ khóa)
static char* (*orig_strstr)(const char *haystack, const char *needle);
static char* hook_strstr(const char *haystack, const char *needle) {
    if (needle && (strcmp(needle, "substrate") == 0 || strcmp(needle, "frida") == 0 || strcmp(needle, "CFLBypass") == 0)) {
        return NULL;
    }
    return orig_strstr(haystack, needle);
}

// Hàm ghi log ra file
static void LogToFile(NSString *msg) {
    NSString *docDir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *path = [docDir stringByAppendingPathComponent:@"cfl_log.txt"];
    NSString *text = [msg stringByAppendingString:@"\n"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!fh) {
        [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } else {
        [fh seekToEndOfFile];
        [fh writeData:[text dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    }
}

%ctor {
    @autoreleasepool {
        LogToFile(@"=== Tweak Bat Dau Chay ===");
        
        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);
        
        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);
        
        void *dyld_sym = dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        if (dyld_sym) MSHookFunction(dyld_sym, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);

        void *strstr_sym = dlsym(RTLD_DEFAULT, "strstr");
        if (strstr_sym) MSHookFunction(strstr_sym, (void *)hook_strstr, (void **)&orig_strstr);
        
        LogToFile(@"=== Da kich hoat Bypass (Khong co Menu) ===");
    }
}
