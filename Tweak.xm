#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <fcntl.h>
#import <dlfcn.h>
#import <string.h>
#import <ctype.h>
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
    const char *our_name = "KuboomBypass.dylib";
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
typedef int (*ptrace_fn_t)(int, int, void *, int);
static ptrace_fn_t orig_ptrace = NULL;

static int hook_ptrace(int req, int pid, void *addr, int data) {
    if (req == PT_DENY_ATTACH) return 0;
    if (orig_ptrace) return orig_ptrace(req, pid, addr, data);
    return 0;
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
static uint32_t hook_dyld_image_count(void) {
    uint32_t c = orig_dyld_image_count();
    return c > 0 ? (c - 1) : 0;
}
#endif

#if ENABLE_DYLD_NAME_HOOK
static const char* (*orig_dyld_get_image_name)(uint32_t);
static const char* hook_dyld_get_image_name(uint32_t image_index) {
    const char *name = orig_dyld_get_image_name(image_index);
    if (name && (strstr(name, "KuboomBypass") || strstr(name, "Substrate") || strstr(name, "ElleKit") || strstr(name, "substitute"))) {
        return "/usr/lib/system/libsystem_kernel.dylib";
    }
    return name;
}
#endif

#if ENABLE_STRSTR_HOOK
static BOOL contains_ci(const char *haystack, const char *needle) {
    if (!haystack || !needle || !*needle) return NO;
    size_t nlen = strlen(needle);
    for (const char *p = haystack; *p; p++) {
        size_t i = 0;
        while (i < nlen && p[i] && tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) {
            i++;
        }
        if (i == nlen) return YES;
    }
    return NO;
}

static char* (*orig_strstr)(const char *, const char *);
static char* hook_strstr(const char *haystack, const char *needle) {
    if (!orig_strstr) return NULL;
    if (haystack && needle && (
        contains_ci(needle, "substrate") ||
        contains_ci(needle, "kuboombypass") ||
        contains_ci(needle, "kuboom") ||
        contains_ci(needle, "frida") ||
        contains_ci(needle, "cydia"))) {
        return NULL;
    }
    return orig_strstr(haystack, needle);
}
#endif

// ==========================================
// 2. HASH & FILE ACCESS HOOKS
// ==========================================
#if ENABLE_HASH_HOOKS
static unsigned char* (*orig_CC_MD5)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char* hook_CC_MD5(const void *data, CC_LONG len, unsigned char *md) {
    if (md) memset(md, 0, CC_MD5_DIGEST_LENGTH);
    return md;
}

static unsigned char* (*orig_CC_SHA256)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char* hook_CC_SHA256(const void *data, CC_LONG len, unsigned char *md) {
    if (md) memset(md, 0, CC_SHA256_DIGEST_LENGTH);
    return md;
}
#endif

#if ENABLE_OPEN_HOOK
static int (*orig_open)(const char *path, int oflag, ...);
static int hook_open(const char *path, int oflag, ...) {
    if (path && (strstr(path, ".app/kuboom") || strstr(path, ".app/Kuboom") || strstr(path, ".app/KUBOOM"))) {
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
// 3. ORIENTATION & PASSTHROUGH MENU OVERLAY
// ==========================================
#if ENABLE_MENU_OVERLAY
@interface TweakRootVC : UIViewController
@end

@implementation TweakRootVC
- (BOOL)shouldAutorotate {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskLandscape;
}

- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation {
    return UIInterfaceOrientationLandscapeRight;
}
@end

@interface PassthroughWindow : UIWindow
@end

@implementation PassthroughWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) {
        return nil;
    }
    return hit;
}
@end

@interface MenuActionTarget : NSObject
@property (nonatomic, strong) UIView *panelView;
- (void)onFabTapped:(UIButton *)sender;
@end

@implementation MenuActionTarget
- (void)onFabTapped:(UIButton *)sender {
    if (!self.panelView) return;
    self.panelView.hidden = !self.panelView.hidden;
}
@end

static PassthroughWindow *g_win = nil;
static MenuActionTarget *g_menuTarget = nil;
static UIButton *g_fabBtn = nil;
static UIView *g_panelView = nil;
static BOOL g_sceneAttached = NO;

static CGRect CurrentLandscapeBounds(void) {
    CGRect bounds = [UIScreen mainScreen].bounds;
    if (bounds.size.width < bounds.size.height) {
        CGFloat tmp = bounds.size.width;
        bounds.size.width = bounds.size.height;
        bounds.size.height = tmp;
    }
    return bounds;
}

static void LayoutMenuSubviews(CGRect bounds) {
    CGFloat fabSize = 48.0;
    if (g_fabBtn) {
        g_fabBtn.frame = CGRectMake(
            (bounds.size.width - fabSize) * 0.5,
            (bounds.size.height - fabSize) * 0.5,
            fabSize,
            fabSize
        );
        g_fabBtn.layer.cornerRadius = fabSize * 0.5;
    }

    if (g_panelView) {
        CGFloat panelW = 240.0;
        CGFloat panelH = 150.0;
        g_panelView.frame = CGRectMake(
            (bounds.size.width - panelW) * 0.5,
            (bounds.size.height - panelH) * 0.5 + 95.0,
            panelW,
            panelH
        );
    }
}

static void TryAttachOrShowMenu(NSInteger attempt, NSInteger maxAttempts) {
    CGRect bounds = CurrentLandscapeBounds();

    if (!g_win) {
        g_win = [[PassthroughWindow alloc] initWithFrame:bounds];
        g_win.backgroundColor = [UIColor clearColor];

        TweakRootVC *rootVC = [[TweakRootVC alloc] init];
        rootVC.view.frame = bounds;
        rootVC.view.backgroundColor = [UIColor clearColor];
        g_win.rootViewController = rootVC;

        if (!g_menuTarget) {
            g_menuTarget = [[MenuActionTarget alloc] init];
        }

        UIView *panel = [[UIView alloc] initWithFrame:CGRectZero];
        panel.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.8];
        panel.layer.cornerRadius = 12.0;
        panel.hidden = YES;
        [rootVC.view addSubview:panel];
        g_panelView = panel;
        g_menuTarget.panelView = panel;

        UIButton *fab = [UIButton buttonWithType:UIButtonTypeSystem];
        fab.backgroundColor = [[UIColor redColor] colorWithAlphaComponent:0.85];
        [fab setTitle:@"EMPTY" forState:UIControlStateNormal];
        [fab setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        fab.titleLabel.font = [UIFont boldSystemFontOfSize:18.0];
        [fab addTarget:g_menuTarget action:@selector(onFabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [rootVC.view addSubview:fab];
        g_fabBtn = fab;
    }

    BOOL foundActiveScene = NO;
    if (@available(iOS 13.0, *)) {
        UIWindowScene *targetScene = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                if (ws.activationState == UISceneActivationStateForegroundActive) {
                    targetScene = ws;
                    foundActiveScene = YES;
                    break;
                }
                if (!targetScene) {
                    targetScene = ws;
                }
            }
        }
        if (targetScene && g_win.windowScene != targetScene) {
            g_win.windowScene = targetScene;
            g_sceneAttached = YES;
        } else if (targetScene) {
            g_sceneAttached = YES;
        }
    } else {
        foundActiveScene = YES;
        g_sceneAttached = YES;
    }

    g_win.frame = bounds;
    g_win.rootViewController.view.frame = bounds;
    LayoutMenuSubviews(bounds);
    g_win.windowLevel = UIWindowLevelAlert + 1000;
    g_win.hidden = NO;

    if ((!foundActiveScene || !g_sceneAttached) && attempt < maxAttempts) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            TryAttachOrShowMenu(attempt + 1, maxAttempts);
        });
    } else if (attempt < 5) {
        // Re-assert visibility a few times right after scene appears in case Unity resets windows on scene load
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            TryAttachOrShowMenu(attempt + 1, maxAttempts);
        });
    }
}

static void SetupMenu(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        TryAttachOrShowMenu(1, 15);
    });
}
#endif

// ==========================================
// 4. CONSTRUCTOR
// ==========================================
%ctor {
#if ENABLE_UNLINK_SELF
    unlink_our_dylib();
#endif

#if ENABLE_PTRACE_HOOK
    void *ptrace_addr = dlsym(RTLD_DEFAULT, "ptrace");
    if (ptrace_addr) {
        MSHookFunction(ptrace_addr, (void *)hook_ptrace, (void **)&orig_ptrace);
    }
#endif

#if ENABLE_SYSCTL_HOOK
    MSHookFunction((void *)sysctl, (void *)hook_sysctl, (void **)&orig_sysctl);
#endif

#if ENABLE_DYLD_COUNT_HOOK
    MSHookFunction((void *)_dyld_image_count, (void *)hook_dyld_image_count, (void **)&orig_dyld_image_count);
#endif

#if ENABLE_DYLD_NAME_HOOK
    MSHookFunction((void *)_dyld_get_image_name, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);
#endif

#if ENABLE_STRSTR_HOOK
    MSHookFunction((void *)strstr, (void *)hook_strstr, (void **)&orig_strstr);
#endif

#if ENABLE_HASH_HOOKS
    MSHookFunction((void *)CC_MD5, (void *)hook_CC_MD5, (void **)&orig_CC_MD5);
    MSHookFunction((void *)CC_SHA256, (void *)hook_CC_SHA256, (void **)&orig_CC_SHA256);
#endif

#if ENABLE_OPEN_HOOK
    MSHookFunction((void *)open, (void *)hook_open, (void **)&orig_open);
#endif

#if ENABLE_MENU_OVERLAY
    SetupMenu();
#endif
}
