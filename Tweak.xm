#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <string.h>
#import <mach-o/dyld.h>

// ==========================================
// PHẦN 1: BYPASS (GIỮ NGUYÊN)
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

// ==========================================
// PHẦN 2: MENU XUYÊN THẤU + HỖ TRỢ XOAY NGANG
// ==========================================

// 1. Tạo ViewController riêng để ép xoay ngang
@interface TweakRootVC : UIViewController
@end
@implementation TweakRootVC
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
@end

// 2. Tạo Window xuyên thấu
static UIButton *g_fab = nil;
static UIView *g_panel = nil;

@interface PassthroughWindow : UIWindow
@end
@implementation PassthroughWindow
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (g_fab && !g_fab.hidden) {
        CGPoint p = [g_fab convertPoint:point fromWindow:self];
        if ([g_fab pointInside:p withEvent:event]) return YES;
    }
    if (g_panel && !g_panel.hidden) {
        CGPoint p = [g_panel convertPoint:point fromWindow:self];
        if ([g_panel pointInside:p withEvent:event]) return YES;
    }
    return NO; 
}
@end

static PassthroughWindow *g_win = nil;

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
    
    UIWindowScene *scene = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) {
            scene = (UIWindowScene *)sc;
            break;
        }
    }
    if (!scene) return;

    if (!g_win) {
        g_win = [[PassthroughWindow alloc] initWithWindowScene:scene];
        g_win.windowLevel = UIWindowLevelAlert + 1;
        g_win.backgroundColor = [UIColor clearColor];
        // Sử dụng TweakRootVC thay vì UIViewController thường
        g_win.rootViewController = [[TweakRootVC alloc] init];
        g_win.rootViewController.view.backgroundColor = [UIColor clearColor];
        [g_win makeKeyAndVisible];
    }
    
    if (!g_fab) {
        // Tính toán lại tọa độ cho màn hình ngang
        CGRect screenBounds = g_win.bounds;
        CGFloat fabSize = 50;
        g_fab = [UIButton buttonWithType:UIButtonTypeCustom];
        // Đặt ở góc phải trên cùng, nhưng né tai thỏ (notch) một chút
        g_fab.frame = CGRectMake(screenBounds.size.width - 80, 40, fabSize, fabSize);
        
        g_fab.backgroundColor = [UIColor colorWithRed:0.1 green:0.1 blue:0.1 alpha:0.8];
        g_fab.layer.cornerRadius = fabSize / 2;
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
        CGRect bounds = g_win.bounds;
        g_panel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 150)];
        g_panel.center = CGPointMake(bounds.size.width / 2, bounds.size.height / 2);
        g_panel.backgroundColor = [UIColor colorWithRed:0.05 green:0.05 blue:0.05 alpha:0.95];
        g_panel.layer.cornerRadius = 15;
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
        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);
        
        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);
        
        void *dyld_sym = dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        if (dyld_sym) MSHookFunction(dyld_sym, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);
        
        NSLog(@"[CFL Bypass] Da kich hoat Bypass + Menu Xoay Ngang!");

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[CFLMenuUI shared] attach];
            [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *t) {
                [[CFLMenuUI shared] attach];
            }];
        });
    }
}
