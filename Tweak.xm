#import <Foundation/Foundation.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <dlfcn.h>

// 1. Chặn ptrace
static int (*orig_ptrace)(int request, int pid, void *addr, int data);
static int hook_ptrace(int request, int pid, void *addr, int data) {
    if (request == 31) return 0; 
    return orig_ptrace(request, pid, addr, data);
}

// 2. Chặn sysctl (Debug check)
static int (*orig_sysctl)(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (name[0] == 1 && name[1] == 14 && ret == 0) {
        struct kinfo_proc *info = (struct kinfo_proc *)oldp;
        info->kp_proc.p_flag &= ~0x00000800; // Xóa cờ P_TRACED
    }
    return ret;
}

%ctor {
    @autoreleasepool {
        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);
        
        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);
        
        NSLog(@"[CFL Bypass] Da kich hoat Bypass An Toan!");
    }
}
