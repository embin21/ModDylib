#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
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
                    char *dylib_name = (char *)dc + dc->dylib
