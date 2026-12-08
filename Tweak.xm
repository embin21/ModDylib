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
    if (request == 31) return 0; // PT_DENY_ATTACH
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
// PHẦN 2: BIẾN TOÀN CỤC CHO MENU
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
// PHẦN 3: GIAO DIỆN MENU IMGUI STYLE
// ==========================================
@interface ImGuiMenu : NSObject
+ (instancetype)shared;
- (void)buildMenuInView:(UIView *)rootView;
@end

@implementation ImGuiMenu

+ (instancetype)shared {
    static ImGuiMenu *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [ImGuiMenu new]; });
    return inst;
}

- (void)buildMenuInView:(UIView *)rootView {
    if (g_floatingBtn) return; // Đã tạo rồi thì bỏ qua
    
    CGFloat screenW = rootView.bounds.size.width;
    CGFloat screenH = rootView.bounds.size.height;
    
    // 1. Nút nổi (Floating Button)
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
    
    // 2. Khung Menu Chính
    CGFloat panelW = screenW * 0.75; 
    CGFloat panelH = screenH * 0.8;
    g_menuPanel = [[UIView alloc] initWithFrame:CGRectMake((screenW - panelW)/2, (screenH - panelH)/2, panelW, panelH)];
    g_menuPanel.backgroundColor = [UIColor colorWithRed:0.1 green:0.1 blue:0.12 alpha:0.95];
    g_menuPanel.layer.cornerRadius = 12;
    g_menuPanel.layer.borderWidth = 1;
    g_menuPanel.layer.borderColor = [UIColor colorWithRed:0.3 green:0.3 blue:0.35 alpha:1].CGColor;
    g_menuPanel.hidden = YES;
    [rootView addSubview:g_menuPanel];
    
    // 3. Thanh Sidebar (Bên trái)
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
    
    // Các Tab
    NSArray *tabs = @[@"AIM", @"VISUALS", @"MISC"];
    g_tabButtons = [NSMutableArray array];
    CGFloat yOffset = 70;
    for (int i=0; i<tabs.count; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.frame = CGRectMake(10, yOffset, sidebarW-20, 40);
        [btn setTitle:tabs[i] forState:UIControlStateNormal];
        [btn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        btn.titleEdgeInsets = UIEdgeInsetsMake(0, 15, 0, 0);
        btn.tag = i;
        [btn addTarget:self action:@selector(tabSelected:) forControlEvents:UIControlEventTouchUpInside];
        [sidebar addSubview:btn];
        [g_tabButtons addObject:btn];
        yOffset += 45;
    }
    
    // 4. Vùng Nội dung (Bên phải)
    g_contentArea = [[UIView alloc] initWithFrame:CGRectMake(sidebarW + 20, 20, panelW - sidebarW - 40, panelH - 40)];
    [g_menuPanel addSubview:g_contentArea];
    
    // Hiển thị Tab đầu tiên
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
    
    if (tab == 0) { // AIM
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, g_contentArea.bounds.size.width, 30)];
        title.text = @"AIMBOT SETTINGS"; title.textColor = [UIColor whiteColor]; title.font = [UIFont boldSystemFontOfSize:18];
        [g_contentArea addSubview:title];
        
        [self addToggle:@"Enable Aimbot" y:50 isOn:g_Aimbot action:@selector(toggleAim:)];
        [self addSlider:@"Aim FOV" y:110 min:50 max:360 value:g_FOV action:@selector(fovChanged:)];
    } else if (tab == 1) { // VISUALS
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, g_contentArea.bounds.size.width, 30)];
        title.text = @"VISUALS"; title.textColor = [UIColor whiteColor]; title.font = [UIFont boldSystemFontOfSize:18];
        [g_contentArea addSubview:title];
        
        [self addToggle:@"Wallhack / ESP" y:50 isOn:g_Wallhack action:@selector(toggleWall:)];
    } else { // MISC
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
    sw.on = isOn;
    sw.onTintColor = [UIColor colorWithRed:0.2 green:0.5 blue:0.9 alpha:1];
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
        // 1. Bật Bypass
        void *ptrace_sym = dlsym(RTLD_DEFAULT, "ptrace");
        if (ptrace_sym) MSHookFunction(ptrace_sym, (void *)hook_ptrace, (void **)&orig_ptrace);
        
        void *sysctl_sym = dlsym(RTLD_DEFAULT, "sysctl");
        if (sysctl_sym) MSHookFunction(sysctl_sym, (void *)hook_sysctl, (void **)&orig_sysctl);
        
        void *dyld_sym = dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
        if (dyld_sym) MSHookFunction(dyld_sym, (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);
        
        NSLog(@"[CFL Bypass] Da kich hoat Bypass + Menu ImGui!");

        // 2. Gắn Menu (sau 4 giây để game load xong)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIWindow *gameWindow = nil;
            for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
                    for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                        if (w.isKeyWindow) { gameWindow = w; break; }
                    }
                }
            }
            
            if (gameWindow && gameWindow.rootViewController) {
                // Gắn trực tiếp vào View của game để không bị xoay màn hình dọc
                [[ImGuiMenu shared] buildMenuInView:gameWindow.rootViewController.view];
            }
        });
    }
}
