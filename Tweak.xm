#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
//#import <sys/ptrace.h>
#import <dlfcn.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <CommonCrypto/CommonCrypto.h>

#ifndef PT_DENY_ATTACH
#define PT_DENY_ATTACH 31
#endif

#ifndef P_TRACED
#define P_TRACED 0x00000800
#endif

extern int ptrace(int request, pid_t pid, caddr_t addr, int data);

// ==========================================
// CỜ BẬT/TẮT TỪNG HOOK (0 = TẮT, 1 = BẬT)
// ==========================================
#define ENABLE_PTRACE_HOOK          1
#define ENABLE_SYSCTL_HOOK          1
#define ENABLE_DYLD_NAME_HOOK       1
#define ENABLE_DYLD_COUNT_HOOK      0
#define ENABLE_UNLINK_SELF          0
#define ENABLE_STRSTR_HOOK          0
#define ENABLE_HASH_HOOKS           0
#define ENABLE_OPEN_HOOK            0
#define ENABLE_MENU_OVERLAY         1

// ==========================================
// 1. BYPASS / ANTI-DEBUG / MODULE
// ==========================================
#if ENABLE_UNLINK_SELF
static void unlink_our_dylib(void) {
    const char *our_name = "CFLBypass.dylib";
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, our_name)) {
            const struct mach_header_64 *header = (const struct mach_header_64 *)_dyld_get_image_header(0);
            if (!header) continue;
            uint8_t *cmd_ptr = (uint8_t *)(header + 1);
            for (uint32_t j = 0; j < header->ncmds; j++) {
                struct load_command *lc = (struct load_command *)cmd_ptr;
                if (lc->cmd == LC_LOAD_DYLIB) {
                    struct dylib_command *dc = (struct dylib_command *)lc;
                    char *dylib_name = (char *)dc + dc->dylib.name.offset;
                    if (strstr(dylib_name, our_name)) {
                        dc->cmd = LC_UUID;
                        break;
                    }
                }
                cmd_ptr += lc->cmdsize;
            }
            break;
        }
    }
}
#endif

#if ENABLE_PTRACE_HOOK
static int (*orig_ptrace)(int, int, void *, int);
static int hook_ptrace(int req, int pid, void *addr, int data) {
    if (req == PT_DENY_ATTACH) return 0;
    return orig_ptrace(req, pid, addr, data);
}
#endif

#if ENABLE_SYSCTL_HOOK
static int (*orig_sysctl)(int *, u_int, void *, size_t *, void *, size_t);
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (namelen >= 2 && name[0] == CTL_KERN && name[1] == KERN_PROC && ret == 0 && oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
        struct kinfo_proc *info = (struct kinfo_proc *)oldp;
        info->kp_proc.p_flag &= ~P_TRACED;
    }
    return ret;
}
#endif

#if ENABLE_DYLD_COUNT_HOOK
static uint32_t (*orig_dyld_image_count)(void);
static uint32_t hook_dyld
