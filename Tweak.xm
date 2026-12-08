#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <dlfcn.h>

// ---------------------------------------------------------
// 1. CHỐNG DEBUGGER (Chặn ptrace)
// ---------------------------------------------------------
static int (*orig_ptrace)(int request, int pid, void *addr, int data);
static int hook_ptrace(int request, int pid, void *addr, int data) {
    // 31 là PT_DENY_ATTACH (Chặn debugger đính kèm)
    if (request == 31) {
        NSLog(@"[CFL Bypass] Da chan ptrace thanh cong!");
        return 0; 
    }
    return orig_ptrace(request, pid, addr, data);
}

// ---------------------------------------------------------
// 2. CHỐNG PHÁT HIỆN JB (Chặn sysctl check P_TRACED)
// ---------------------------------------------------------
static int (*orig_sysctl)(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    
    // Nếu TSS hỏi thông tin tiến trình (KERN_PROC)
    if (name[0] == 1 && name[1] == 14 && ret == 0) {
        struct kinfo_proc *info = (struct kinfo_proc *)oldp;
        // Xóa cờ P_TRACED (bị debug) đi
        info->kp_proc.p_flag &= ~0x00000800; 
    }
    return ret;
}

// ---------------------------------------------------------
// 3. ẨN FILE DYLIB CỦA BIN (Chặn _dyld_image_count)
// ---------------------------------------------------------
static uint32_t (*orig_dyld_image_count)(void);
static uint32_t hook_dyld_image_count(void) {
    uint32_t count = orig_dyld_image_count();
    // Trả về bớt 1 file (file CFLBypass.dylib của Bin) để TSS không thấy
    return count > 0 ? count - 1 : 0; 
}

// ---------------------------------------------------------
// 4. ẨN ĐƯỜNG DẪN DYLIB (Chặn _dyld_get_image_name)
// ---------------------------------------------------------
static const char* (*orig_dyld_get_image_name)(uint32_t image_index);
static const char* hook_dyld_get_image_name(uint32_t image_index) {
    const char* name = orig_dyld_get_image_name(image_index);
    if (name && strstr(name, "CFLBypass.dylib")) {
        return "/usr/lib/system/libsystem_kernel.dylib"; // Trả về file hệ thống giả
    }
    return name;
}

// ---------------------------------------------------------
// 5. CHẶN QUÉT FILE JAILBREAK (Chặn stat và access)
// ---------------------------------------------------------
static int (*orig_stat)(const char *path, struct stat *buf);
static int hook_stat(const char *path, struct stat *buf) {
    if (path && (strstr(path, "Cydia") || strstr(path, "Sileo") || strstr(path, "substrate") || strstr(path, "frida"))) {
        return -1; // Báo không tìm thấy file
    }
    return orig_stat(path, buf);
}

static int (*orig_access)(const char *path, int mode);
static int hook_access(const char *path, int mode) {
    if (path && (strstr(path, "Cydia") || strstr(path, "Sileo") || strstr(path, "substrate"))) {
        return -1; 
    }
    return orig_access(path, mode);
}

// ---------------------------------------------------------
// KHỞI TẠO HOOK
// ---------------------------------------------------------
%ctor {
    @autoreleasepool {
        NSLog(@"[CFL Bypass] Dang tai Bypass Anti-Cheat...");
        
        // Hook Debugger
        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);
        
        // Hook Sysctl
        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);
        
        // Hook File Checking
        void *stat_sym = dlsym(RTLD_DEFAULT, "stat");
        if (stat_sym) MSHookFunction(stat_sym, (void *)hook_stat, (void **)&orig_stat);
        
        void *access_sym = dlsym(RTLD_DEFAULT, "access");
        if (access_sym) MSHookFunction(access_sym, (void *)hook_access, (void **)&orig_access);
        
        // Hook Dyld (Ẩn dylib)
        void *dyld_count_sym = dlsym(RTLD_DEFAULT, "_dyld_image_count");
        if (dyld_count_sym) MSHookFunction(dyld_count_sym, (void *)hook_dyld_image_count, (void **)&orig_dyld_image_count);
        
        void *dyld_name_sym = dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        if (dyld_name_sym) MSHookFunction(dyld_name_sym, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);
        
        NSLog(@"[CFL Bypass] Da kich hoat xong Bypass!");
    }
}
