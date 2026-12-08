#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <string.h>
#import <mach-o/dyld.h>

// ==========================================
// PHẦN 1: BYPASS ANTI-CHEAT (TÀNG HÌNH)
// ==========================================
static int (*orig_ptrace)(int request, int pid, void *addr, int data);
static int hook_ptrace(int request, int pid, void *addr, int data) {
    if (request == 31) return 0;
    return orig_ptrace(request, pid, addr, data);
}

static int (*orig_sysctl)(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (name[0] == 1 && name[1] == 14 && ret == 0) {
        struct kinfo_proc *info = (struct kinfo_proc *)oldp;
        info->kp_proc.p_flag &= ~0x00000800;
    }
    return ret;
}

static const char* (*orig_dyld_get_image_name)(uint32_t image_index);
static const char* hook_dyld_get_image_name(uint32_t image_index) {
    const char* real_name = orig_dyld_get_image_name(image_index);
    if (real_name && (strstr(real_name, "CFLBypass") || strstr(real_name, "Substrate"))) {
        return "/usr/lib/system/libsystem_kernel.dylib";
    }
    return real_name;
}

static char* (*orig_strstr)(const char *haystack, const char *needle);
static char* hook_strstr(const char *haystack, const char *needle) {
    if (needle && (strcmp(needle, "substrate") == 0 || strcmp(needle, "frida") == 0 || strcmp(needle, "CFLBypass") == 0)) {
        return NULL;
    }
    return orig_strstr(haystack, needle);
}

// ==========================================
// PHẦN 2: GIAO DIỆN MENU CƠ BẢN
// ==========================================
static UIWindow *g_win = nil;
static UIButton *g_fab = nil;
static UIView *g_panel = nil;

@interface CFLMenuUI : NSObject
+ (instancetype)shared;
- (void)attach;
- (void)togglePanel;
@end

@implementation CFLMenuUI

+ (instancetype)shared {
    static CFLMenuUI *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [CFLMenuUI new]; });
    return inst;
}

- (void)attach {
    if (g_fab && g_fab.superview) return;
    
    // Tìm WindowScene trên iOS 15+
    UIWindowScene *scene = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) {
            scene = (UIWindowScene *)sc;
            break;
        }
    }
    if (!scene) return;

    if (!g_win) {
        g_win = [[UIWindow alloc] initWithWindowScene:scene];
        g_win.windowLevel = UIWindowLevelAlert + 1;
        g_win.backgroundColor = [UIColor clearColor];
        g_win.rootViewController = [[UIViewController alloc] init];
        g_win.rootViewController.view.backgroundColor = [UIColor clearColor];
        [g_win makeKeyAndVisible];
    }
    
    if (!g_fab) {
        g_fab = [UIButton buttonWithType:UIButtonTypeCustom];
        g_fab.frame = CGRectMake(g_win.bounds.size.width - 60, 100, 50, 50);
        g_fab.backgroundColor = [UIColor colorWithRed:0.1 green:0.1 blue:0.1 alpha:0.8];
        g_fab.layer.cornerRadius = 25;
        g_fab.layer.borderWidth = 2;
        g_fab.layer.borderColor = [UIColor greenColor].CGColor;
        [g_fab setTitle:@"E" forState:UIControlStateNormal];
        [g_fab setTitleColor:[UIColor greenColor] forState:UIControlStateNormal];
        [g_fab addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    }
    [g_win.rootViewController.view addSubview:g_fab];
}

- (void)togglePanel {
    if (!g_panel) {
        g_panel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 200, 100)];
        g_panel.center = g_win.center;
        g_panel.backgroundColor = [UIColor blackColor];
        g_panel.layer.cornerRadius = 10;
        g_panel.layer.borderWidth = 1;
        g_panel.layer.borderColor = [UIColor greenColor].CGColor;
        
        UILabel *lbl = [[UILabel alloc] initWithFrame:g_panel.bounds];
        lbl.text = @"MENU TEST OK";
        lbl.textColor = [UIColor whiteColor];
        lbl.textAlignment = NSTextAlignmentCenter;
        [g_panel addSubview:lbl];
        
        [g_win.rootViewController.view addSubview:g_panel];
    }
    g_panel.hidden = !g_panel.hidden;
}

@end

// ==========================================
// PHẦN 3: KHỞI TẠO
// ==========================================
%ctor {
    @autoreleasepool {
        // Kích hoạt Bypass
        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);
        
        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);
        
        void *dyld_sym = dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        if (dyld_sym) MSHookFunction(dyld_sym, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);

        void *strstr_sym = dlsym(RTLD_DEFAULT, "strstr");
        if (strstr_sym) MSHookFunction(strstr_sym, (void *)hook_strstr, (void **)&orig_strstr);
        
        NSLog(@"[CFL Bypass] Da kich hoat Bypass + Menu!");

        // Kích hoạt Menu (Đợi 3s cho game load xong)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[CFLMenuUI shared] attach];
            // Tự động kiểm tra và gắn lại Menu mỗi 2s (chống mất UI)
            [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *t) {
                [[CFLMenuUI shared] attach];
            }];
        });
    }
}
