#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>

// ==========================================
// PHẦN 1: GHOST BYPASS (XÓA DẤU VẾT & ẨN DYLIB)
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
                    if (strstr(dylib_name, our_name)) {
                        dc->cmd = LC_UUID; // Đổi thành LC_UUID để TSS không thấy dylib
                        break;
                    }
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
        info->kp_proc.p_flag &= ~0x00000800; // Xóa cờ debug
    }
    return ret;
}

static uint32_t (*orig_dyld_image_count)(void);
static uint32_t hook_dyld_image_count(void) {
    uint32_t count = orig_dyld_image_count();
    return count > 0 ? count - 1 : 0;
}

static const char* (*orig_dyld_get_image_name)(uint32_t);
static const char* hook_dyld_get_image_name(uint32_t image_index) {
    const char* name = orig_dyld_get_image_name(image_index);
    if (name && (strstr(name, "CFLBypass") || strstr(name, "Substrate"))) {
        return "/usr/lib/system/libsystem_kernel.dylib";
    }
    return name;
}

static char* (*orig_strstr)(const char *, const char *);
static char* hook_strstr(const char *haystack, const char *needle) {
    if (needle && (strcmp(needle, "substrate") == 0 || strcmp(needle, "CFLBypass") == 0 || strcmp(needle, "frida") == 0)) {
        return NULL;
    }
    return orig_strstr(haystack, needle);
}

// ==========================================
// PHẦN 2: BIẾN TOÀN CỤC
// ==========================================
static bool g_Aimbot = false;
static bool g_Wallhack = false;
static bool g_DamageHack = false;
static float g_FOV = 186.0f;

static UIButton *g_floatingBtn = nil;
static UIView *g_menuPanel = nil;
static UIView *g_contentArea = nil;
static NSMutableArray *g_tabButtons = nil;
static NSInteger g_currentTab = 0;

// ==========================================
// PHẦN 3: GIAO DIỆN MENU IMGUI
// ==========================================
// Class ép xoay ngang
@interface TweakRootVC : UIViewController
@end
@implementation TweakRootVC
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeRight; }
@end

// Class Window xuyên thấu
@interface PassthroughWindow : UIWindow
@end
@implementation PassthroughWindow
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (g_floatingBtn && !g_floatingBtn.hidden) {
        if ([g_floatingBtn pointInside:[g_floatingBtn convertPoint:point fromView:nil] withEvent:event]) return YES;
    }
    if (g_menuPanel && !g_menuPanel.hidden) {
        if ([g_menuPanel pointInside:[g_menuPanel convertPoint:point fromView:nil] withEvent:event]) return YES;
    }
    return NO;
}
@end

static PassthroughWindow *g_win = nil;

@interface ImGuiMenu : NSObject
+ (instancetype)shared;
- (void)setupWindow;
@end

@implementation ImGuiMenu

+ (instancetype)shared {
    static ImGuiMenu *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [ImGuiMenu new]; });
    return inst;
}

- (void)setupWindow {
    if (g_win) return;
    
    UIWindowScene *scene = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]] && sc.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)sc;
            break;
        }
    }
    if (!scene) return;

    g_win = [[PassthroughWindow alloc] initWithWindowScene:scene];
    g_win.windowLevel = UIWindowLevelNormal + 100; 
    g_win.backgroundColor = [UIColor clearColor];
    g_win.rootViewController = [[TweakRootVC alloc] init]; // Ép xoay ngang
    g_win.rootViewController.view.backgroundColor = [UIColor clearColor];
    [g_win makeKeyAndVisible];
    
    UIView *rootView = g_win.rootViewController.view;
    CGFloat screenW = rootView.bounds.size.width;
    CGFloat screenH = rootView.bounds.size.height;

    // Nút nổi
    g_floatingBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    g_floatingBtn.frame = CGRectMake(screenW - 70, 50, 50, 50);
    g_floatingBtn.backgroundColor = [UIColor colorWithRed:0.1 green:0.1 blue:0.12 alpha:0.85];
    g_floatingBtn.layer.cornerRadius = 25;
    g_floatingBtn.layer.borderColor = [UIColor colorWithRed:0.2 green:0.6 blue:1.0 alpha:1].CGColor;
    g_floatingBtn.layer.borderWidth = 2;
    [g_floatingBtn setTitle:@"M" forState:UIControlStateNormal];
    [g_floatingBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [g_floatingBtn addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [rootView addSubview:g_floatingBtn];

    // Khung Menu
    CGFloat panelW = screenW * 0.75; 
    CGFloat panelH = screenH * 0.8;
    g_menuPanel = [[UIView alloc] initWithFrame:CGRectMake((screenW - panelW)/2, (screenH - panelH)/2, panelW, panelH)];
    g_menuPanel.backgroundColor = [UIColor colorWithRed:0.1 green:0.1 blue:0.12 alpha:0.95];
    g_menuPanel.layer.cornerRadius = 12;
    g_menuPanel.layer.borderWidth = 1;
    g_menuPanel.layer.borderColor = [UIColor colorWithRed:0.3 green:0.3 blue:0.35 alpha:1].CGColor;
    g_menuPanel.hidden = YES;
    [rootView addSubview:g_menuPanel];
    
    // Sidebar
    CGFloat sidebarW = 180;
    UIView *sidebar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, sidebarW, panelH)];
    sidebar.backgroundColor = [UIColor colorWithRed:0.12 green:0.12 blue:0.15 alpha:1];
    sidebar.layer.cornerRadius = 12;
    sidebar.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner;
    [g_menuPanel addSubview:sidebar];
    
    UILabel *logo = [[UILabel alloc] initWithFrame:CGRectMake(15, 20, sidebarW-30, 30)];
    logo.text = @"MadeByBin";
    logo.textColor = [UIColor whiteColor];
    logo.font = [UIFont boldSystemFontOfSize:20];
    [sidebar addSubview:logo];
    
    NSArray *tabs = @[@"AIM", @"VISUALS", @"MISC"];
    g_tabButtons = [NSMutableArray array];
    CGFloat yOffset = 70;
    for (int i=0; i<tabs.count; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.frame = CGRectMake(10, yOffset, sidebarW-20, 40);
        [btn setTitle:tabs[i] forState:UIControlStateNormal];
        [btn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
        btn.tag = i;
        [btn addTarget:self action:@selector(tabSelected:) forControlEvents:UIControlEventTouchUpInside];
        [sidebar addSubview:btn];
        [g_tabButtons addObject:btn];
        yOffset += 45;
    }
    
    g_contentArea = [[UIView alloc] initWithFrame:CGRectMake(sidebarW + 20, 20, panelW - sidebarW - 40, panelH - 40)];
    [g_menuPanel addSubview:g_contentArea];
    
    [self loadTab:0];
}

- (void)toggleMenu {
    g_menuPanel.hidden = !g_menuPanel.hidden;
    if (!g_menuPanel.hidden) {
        [g_menuPanel.superview bringSubviewToFront:g_menuPanel];
        [g_menuPanel.superview bringSubviewToFront:g_floatingBtn];
    }
}

- (void)tabSelected:(UIButton *)sender {
    g_currentTab = sender.tag;
    for (UIButton *btn in g_tabButtons) {
        [btn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
        btn.backgroundColor = [UIColor clearColor];
    }
    [sender setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    sender.backgroundColor = [UIColor colorWithRed:0.2 green:0.5 blue:0.9 alpha:1];
    sender.layer.cornerRadius = 6;
    [self loadTab:g_currentTab];
}

- (void)loadTab:(NSInteger)tab {
    for (UIView *v in g_contentArea.subviews) [v removeFromSuperview];
    
    if (tab == 0) {
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, g_contentArea.bounds.size.width, 30)];
        title.text = @"AIMBOT SETTINGS"; title.textColor = [UIColor whiteColor]; title.font = [UIFont boldSystemFontOfSize:18];
        [g_contentArea addSubview:title];
        [self addToggle:@"Enable Aimbot" y:50 isOn:g_Aimbot action:@selector(toggleAim:)];
        [self addSlider:@"Aim FOV" y:110 min:50 max:360 value:g_FOV action:@selector(fovChanged:)];
    } else if (tab == 1) {
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, g_contentArea.bounds.size.width, 30)];
        title.text = @"VISUALS"; title.textColor = [UIColor whiteColor]; title.font = [UIFont boldSystemFontOfSize:18];
        [g_contentArea addSubview:title];
        [self addToggle:@"Wallhack / ESP" y:50 isOn:g_Wallhack action:@selector(toggleWall:)];
    } else {
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, g_contentArea.bounds.size.width, 30)];
        title.text = @"MISC"; title.textColor = [UIColor whiteColor]; title.font = [UIFont boldSystemFontOfSize:18];
        [g_contentArea addSubview:title];
        [self addToggle:@"Damage x10" y:50 isOn:g_DamageHack action:@selector(toggleDmg:)];
    }
}

- (void)addToggle:(NSString *)label y:(CGFloat)y isOn:(BOOL)isOn action:(SEL)action {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(0, y, 200, 30)];
    lbl.text = label; lbl.textColor = [UIColor whiteColor]; lbl.font = [UIFont systemFontOfSize:15];
    [g_contentArea addSubview:lbl];
    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(g_contentArea.bounds.size.width - 60, y, 51, 31)];
    sw.on = isOn; sw.onTintColor = [UIColor colorWithRed:0.2 green:0.5 blue:0.9 alpha:1];
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [g_contentArea addSubview:sw];
}

- (void)addSlider:(NSString *)label y:(CGFloat)y min:(float)min max:(float)max value:(float)val action:(SEL)action {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(0, y, 200, 30)];
    lbl.text = label; lbl.textColor = [UIColor whiteColor]; lbl.font = [UIFont systemFontOfSize:15];
    [g_contentArea addSubview:lbl];
    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, y + 35, g_contentArea.bounds.size.width, 30)];
    slider.minimumValue = min; slider.maximumValue = max; slider.value = val;
    slider.minimumTrackTintColor = [UIColor colorWithRed:0.2 green:0.5 blue:0.9 alpha:1];
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [g_contentArea addSubview:slider];
}

- (void)toggleAim:(UISwitch *)s { g_Aimbot = s.isOn; }
- (void)toggleWall:(UISwitch *)s { g_Wallhack = s.isOn; }
- (void)toggleDmg:(UISwitch *)s { g_DamageHack = s.isOn; }
- (void)fovChanged:(UISlider *)s { g_FOV = s.value; }

@end

// ==========================================
// PHẦN 4: KHỞI TẠO
// ==========================================
%ctor {
    @autoreleasepool {
        // Bật Ghost Bypass
        unlink_our_dylib();

        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);
        
        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);
        
        void *dyld_count = dlsym(RTLD_DEFAULT, "_dyld_image_count");
        if (dyld_count) MSHookFunction(dyld_count, (void *)hook_dyld_image_count, (void **)&orig_dyld_image_count);

        void *dyld_name = dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        if (dyld_name) MSHookFunction(dyld_name, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);

        void *strstr_sym = dlsym(RTLD_DEFAULT, "strstr");
        if (strstr_sym) MSHookFunction(strstr_sym, (void *)hook_strstr, (void **)&orig_strstr);
        
        NSLog(@"[CFL Bypass] Kich hoat Ghost Bypass + Menu thanh cong!");

        // Bật Menu
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[ImGuiMenu shared] setupWindow];
        });
    }
}
