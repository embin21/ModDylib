#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <string.h>
#import <stdarg.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <CommonCrypto/CommonCrypto.h>

// Bật = 1 để test từng đoạn; Tắt = 0 để giữ ổn định khi tìm trận
#define ENABLE_HASH_HOOKS       0
#define ENABLE_OPEN_HOOK        0
#define ENABLE_STRSTR_HOOK      0
#define ENABLE_DYLD_COUNT_HOOK  0
#define ENABLE_UNLINK_DYLIB     0

// ==========================================
// 1. BYPASS KHỞI TẠO & ẨN MODULE
// ==========================================
#if ENABLE_UNLINK_DYLIB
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

static int (*orig_ptrace)(int, int, void *, int);
static int hook_ptrace(int req, int pid, void *addr, int data) {
    if (req == 31) return 0;
    return orig_ptrace ? orig_ptrace(req, pid, addr, data) : 0;
}

static int (*orig_sysctl)(int *, u_int, void *, size_t *, void *, size_t);
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl ? orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen) : -1;
    if (name && namelen >= 2 && name[0] == CTL_KERN && name[1] == KERN_PROC && ret == 0 && oldp) {
        struct kinfo_proc *info = (struct kinfo_proc *)oldp;
        info->kp_proc.p_flag &= ~P_TRACED;
    }
    return ret;
}

#if ENABLE_DYLD_COUNT_HOOK
static uint32_t (*orig_dyld_image_count)(void);
static uint32_t hook_dyld_image_count(void) {
    uint32_t c = orig_dyld_image_count ? orig_dyld_image_count() : 0;
    return c > 0 ? c - 1 : 0;
}
#endif

static const char *(*orig_dyld_get_image_name)(uint32_t);
static const char *hook_dyld_get_image_name(uint32_t image_index) {
    const char *name = orig_dyld_get_image_name ? orig_dyld_get_image_name(image_index) : NULL;
    if (name && (strstr(name, "CFLBypass") || strstr(name, "Substrate"))) {
        return "/usr/lib/system/libsystem_kernel.dylib";
    }
    return name;
}

#if ENABLE_STRSTR_HOOK
static char *(*orig_strstr)(const char *, const char *);
static char *hook_strstr(const char *haystack, const char *needle) {
    if (!haystack || !needle) return orig_strstr ? orig_strstr(haystack, needle) : NULL;
    if (strcmp(needle, "substrate") == 0 || strcmp(needle, "CFLBypass") == 0 || strcmp(needle, "frida") == 0) {
        return NULL;
    }
    return orig_strstr(haystack, needle);
}
#endif

// ==========================================
// 2. HOOK FILE & HASH (TẠM TẮT KHI TÌM TRẬN)
// ==========================================
#if ENABLE_HASH_HOOKS
static unsigned char *(*orig_CC_MD5)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char *hook_CC_MD5(const void *data, CC_LONG len, unsigned char *md) {
    if (md) memset(md, 0, CC_MD5_DIGEST_LENGTH);
    return md;
}

static unsigned char *(*orig_CC_SHA256)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char *hook_CC_SHA256(const void *data, CC_LONG len, unsigned char *md) {
    if (md) memset(md, 0, CC_SHA256_DIGEST_LENGTH);
    return md;
}
#endif

#if ENABLE_OPEN_HOOK
static int (*orig_open)(const char *path, int oflag, ...);
static int hook_open(const char *path, int oflag, ...) {
    if (path && (strstr(path, ".app/CFL") || strstr(path, ".app/CrossFire"))) {
        return -1;
    }
    if (oflag & O_CREAT) {
        va_list args;
        va_start(args, oflag);
        mode_t mode = (mode_t)va_arg(args, int);
        va_end(args);
        return orig_open(path, oflag, mode);
    }
    return orig_open(path, oflag);
}
#endif

// ==========================================
// 3. GIAO DIỆN MENU NỔI
// ==========================================
@interface MenuController : NSObject
@property (nonatomic, strong) UIWindow *overlayWindow;
@property (nonatomic, strong) UIButton *fabButton;
@property (nonatomic, strong) UIView *menuPanel;
+ (instancetype)shared;
- (void)setup;
- (void)togglePanel;
@end

@interface PassthroughWindow : UIWindow
@end

@implementation PassthroughWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hitView = [super hitTest:point withEvent:event];
    if (hitView == self || hitView == self.rootViewController.view) {
        return nil;
    }
    return hitView;
}
@end

@implementation MenuController

+ (instancetype)shared {
    static MenuController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MenuController alloc] init];
    });
    return instance;
}

- (UIWindowScene *)activeScene {
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]] &&
            sc.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)sc;
        }
    }
    return nil;
}

- (void)setup {
    if (self.overlayWindow) return;

    UIWindowScene *scene = [self activeScene];
    if (scene) {
        self.overlayWindow = [[PassthroughWindow alloc] initWithWindowScene:scene];
    } else {
        self.overlayWindow = [[PassthroughWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }

    self.overlayWindow.windowLevel = UIWindowLevelAlert + 50;
    self.overlayWindow.backgroundColor = [UIColor clearColor];

    UIViewController *rootVC = [[UIViewController alloc] init];
    rootVC.view.backgroundColor = [UIColor clearColor];
    self.overlayWindow.rootViewController = rootVC;
    self.overlayWindow.hidden = NO;

    CGFloat w = self.overlayWindow.bounds.size.width;
    self.fabButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.fabButton.frame = CGRectMake(MAX(20.0, w - 70.0), 50.0, 50.0, 50.0);
    self.fabButton.backgroundColor = [UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:0.88];
    self.fabButton.layer.cornerRadius = 25.0;
    self.fabButton.layer.borderColor = [UIColor systemGreenColor].CGColor;
    self.fabButton.layer.borderWidth = 2.0;
    [self.fabButton setTitle:@"M" forState:UIControlStateNormal];
    self.fabButton.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [self.fabButton addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    [rootVC.view addSubview:self.fabButton];

    self.menuPanel = [[UIView alloc] initWithFrame:CGRectMake(MAX(20.0, w - 230.0), 110.0, 200.0, 110.0)];
    self.menuPanel.backgroundColor = [UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:0.94];
    self.menuPanel.layer.cornerRadius = 10.0;
    self.menuPanel.layer.borderColor = [UIColor systemGreenColor].CGColor;
    self.menuPanel.layer.borderWidth = 1.0;
    self.menuPanel.hidden = YES;
    [rootVC.view addSubview:self.menuPanel];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(10, 10, 180, 24)];
    title.text = @"CFL MOD MENU";
    title.textColor = [UIColor systemGreenColor];
    title.font = [UIFont boldSystemFontOfSize:13];
    title.textAlignment = NSTextAlignmentCenter;
    [self.menuPanel addSubview:title];

    UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(10, 42, 180, 50)];
    status.text = @"Bypass: Active\nReady for offset";
    status.textColor = [UIColor whiteColor];
    status.font = [UIFont systemFontOfSize:12];
    status.numberOfLines = 2;
    status.textAlignment = NSTextAlignmentCenter;
    [self.menuPanel addSubview:status];
}

- (void)togglePanel {
    self.menuPanel.hidden = !self.menuPanel.hidden;
}

@end

static void SetupMenu(void) {
    [[MenuController shared] setup];
}

// ==========================================
// 4. KHỞI TẠO
// ==========================================
%ctor {
    @autoreleasepool {
#if ENABLE_UNLINK_DYLIB
        unlink_our_dylib();
#endif

        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);

        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);

#if ENABLE_DYLD_COUNT_HOOK
        void *dyld_count = dlsym(RTLD_DEFAULT, "_dyld_image_count");
        if (dyld_count) MSHookFunction(dyld_count, (void *)hook_dyld_image_count, (void **)&orig_dyld_image_count);
#endif

        void *dyld_name = dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        if (dyld_name) MSHookFunction(dyld_name, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);

#if ENABLE_STRSTR_HOOK
        void *strstr_sym = dlsym(RTLD_DEFAULT, "strstr");
        if (strstr_sym) MSHookFunction(strstr_sym, (void *)hook_strstr, (void **)&orig_strstr);
#endif

#if ENABLE_HASH_HOOKS
        void *md5_sym = dlsym(RTLD_DEFAULT, "CC_MD5");
        if (md5_sym) MSHookFunction(md5_sym, (void *)hook_CC_MD5, (void **)&orig_CC_MD5);

        void *sha256_sym = dlsym(RTLD_DEFAULT, "CC_SHA256");
        if (sha256_sym) MSHookFunction(sha256_sym, (void *)hook_CC_SHA256, (void **)&orig_CC_SHA256);
#endif

#if ENABLE_OPEN_HOOK
        void *open_sym = dlsym(RTLD_DEFAULT, "open");
        if (open_sym) MSHookFunction(open_sym, (void *)hook_open, (void **)&orig_open);
#endif

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SetupMenu();
        });
    }
}
