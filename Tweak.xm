#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <CommonCrypto/CommonCrypto.h>

// ==========================================
// 1. GHOST BYPASS (GIỮ NGUYÊN)
// ==========================================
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
                    if (strstr(dylib_name, our_name)) { dc->cmd = LC_UUID; break; }
                }
                cmd_ptr += lc->cmdsize;
            }
            break;
        }
    }
}

static int (*orig_ptrace)(int, int, void *, int);
static int hook_ptrace(int req, int pid, void *addr, int data) {
    if (req == 31) return 0;
    return orig_ptrace(req, pid, addr, data);
}

static int (*orig_sysctl)(int *, u_int, void *, size_t *, void *, size_t);
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (name[0] == 1 && name[1] == 14 && ret == 0) {
        struct kinfo_proc *info = (struct kinfo_proc *)oldp;
        info->kp_proc.p_flag &= ~0x00000800;
    }
    return ret;
}

static uint32_t (*orig_dyld_image_count)(void);
static uint32_t hook_dyld_image_count(void) { return orig_dyld_image_count() - 1; }

static const char* (*orig_dyld_get_image_name)(uint32_t);
static const char* hook_dyld_get_image_name(uint32_t image_index) {
    const char* name = orig_dyld_get_image_name(image_index);
    if (name && (strstr(name, "CFLBypass") || strstr(name, "Substrate"))) return "/usr/lib/system/libsystem_kernel.dylib";
    return name;
}

static char* (*orig_strstr)(const char *, const char *);
static char* hook_strstr(const char *haystack, const char *needle) {
    if (needle && (strcmp(needle, "substrate") == 0 || strcmp(needle, "CFLBypass") == 0 || strcmp(needle, "frida") == 0)) return NULL;
    return orig_strstr(haystack, needle);
}

// ==========================================
// 2. CHẶN TÍNH HASH FILE (CHỐNG CRASH TÌM TRẬN)
// ==========================================
// Chặn MD5
static unsigned char* (*orig_CC_MD5)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char* hook_CC_MD5(const void *data, CC_LONG len, unsigned char *md) {
    // Trả về một mã Hash giả (toàn số 0) để đánh lừa TSS
    if (md) memset(md, 0, CC_MD5_DIGEST_LENGTH); 
    return md;
}

// Chặn SHA256
static unsigned char* (*orig_CC_SHA256)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char* hook_CC_SHA256(const void *data, CC_LONG len, unsigned char *md) {
    if (md) memset(md, 0, CC_SHA256_DIGEST_LENGTH);
    return md;
}

// Chặn mở file Binary để đọc (Open)
static int (*orig_open)(const char *path, int oflag, ...);
static int hook_open(const char *path, int oflag, ...) {
    // Nếu TSS cố mở file binary của game để đọc Hash
    if (path && (strstr(path, ".app/CFL") || strstr(path, ".app/CrossFire"))) {
        return -1; // Báo lỗi không tìm thấy file
    }
    va_list args; va_start(args, oflag);
    int mode = va_arg(args, int); va_end(args);
    return orig_open(path, oflag, mode);
}

// ==========================================
// 3. GIAO DIỆN MENU (GIỮ NGUYÊN)
// ==========================================
@interface TweakRootVC : UIViewController
@end
@implementation TweakRootVC
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeRight; }
@end

@interface PassthroughWindow : UIWindow
@end
@implementation PassthroughWindow
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return NO; } // Nhường hoàn toàn cảm ứng
@end
static PassthroughWindow *g_win = nil;
static UIButton *g_fab = nil;

// Hàm tạo Menu (Rút gọn để Bin dễ nhìn)
static void SetupMenu() {
    if (g_win) return;
    UIWindowScene *scene = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]] && sc.activationState == UISceneActivationStateForegroundActive) { scene = (UIWindowScene *)sc; break; }
    }
    if (!scene) return;

    g_win = [[PassthroughWindow alloc] initWithWindowScene:scene];
    g_win.windowLevel = UIWindowLevelNormal + 100;
    g_win.backgroundColor = [UIColor clearColor];
    g_win.rootViewController = [[TweakRootVC alloc] init];
    g_win.rootViewController.view.backgroundColor = [UIColor clearColor];
    [g_win makeKeyAndVisible];

    g_fab = [UIButton buttonWithType:UIButtonTypeCustom];
    g_fab.frame = CGRectMake(g_win.bounds.size.width - 70, 50, 50, 50);
    g_fab.backgroundColor = [UIColor colorWithRed:0.1 green:0.1 blue:0.12 alpha:0.85];
    g_fab.layer.cornerRadius = 25;
    g_fab.layer.borderColor = [UIColor greenColor].CGColor;
    g_fab.layer.borderWidth = 2;
    [g_fab setTitle:@"M" forState:UIControlStateNormal];
    [g_fab addTarget:g_win.rootViewController action:@selector(dismissViewControllerAnimated:completion:) forControlEvents:UIControlEventTouchUpInside];
    [g_win.rootViewController.view addSubview:g_fab];
}

// ==========================================
// 4. KHỞI TẠO
// ==========================================
%ctor {
    @autoreleasepool {
        unlink_our_dylib();

        // Bypass cơ bản
        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);
        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);
        void *dyld_name = dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        if (dyld_name) MSHookFunction(dyld_name, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);
        void *strstr_sym = dlsym(RTLD_DEFAULT, "strstr");
        if (strstr_sym) MSHookFunction(strstr_sym, (void *)hook_strstr, (void **)&orig_strstr);

        // Chặn Hash & Open
        void *md5_sym = dlsym(RTLD_DEFAULT, "CC_MD5");
        if (md5_sym) MSHookFunction(md5_sym, (void *)hook_CC_MD5, (void **)&orig_CC_MD5);
        
        void *sha256_sym = dlsym(RTLD_DEFAULT, "CC_SHA256");
        if (sha256_sym) MSHookFunction(sha256_sym, (void *)hook_CC_SHA256, (void **)&orig_CC_SHA256);
        
        void *open_sym = dlsym(RTLD_DEFAULT, "open");
        if (open_sym) MSHookFunction(open_sym, (void *)hook_open, (void **)&orig_open);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SetupMenu();
        });
    }
}
