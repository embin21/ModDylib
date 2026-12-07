#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <stdarg.h>
#import <substrate.h>
#import <dlfcn.h>

#include "src/ZakaCore.h"

// Khai báo biến
extern bool g_GodMode;
extern bool g_DamageHack;
extern bool g_InstantKill;
extern bool g_SpeedHack;
extern bool g_AttackSpeedHack;
extern bool g_BypassAntiDebug;
extern float g_DamageMul;
extern int ZakaHookCount(void);
extern const char *ZakaLastError(void);
extern unsigned long ZakaUnityBase(void);
extern void ZakaCoreStart(void);

// Anti-debug
static int (*orig_ptrace)(int, int, void*, int);
static int hk_ptrace(int req, int pid, void* addr, int data) {
    if (!orig_ptrace) return 0;
    if (g_BypassAntiDebug && req == 31) return 0;
    return orig_ptrace(req, pid, addr, data);
}

// Log
static void ZakaLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[Zaka] %@", msg);
    NSString *docDir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (!docDir) return;
    NSString *path = [docDir stringByAppendingPathComponent:@"zaka.log"];
    NSString *line = [msg stringByAppendingString:@"\n"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!fh) [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    else { [fh seekToEndOfFile]; [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; [fh closeFile]; }
}

// UI
static UIWindow *g_win = nil;
static UIView *g_panel = nil;
static UIButton *g_fab = nil;
static UISwitch *g_swGod = nil, *g_swDmg = nil, *g_swKill = nil, *g_swDbg = nil;
static UILabel *g_lblState = nil;
static UIButton *g_mulBtn = nil;

@interface ZakaMenuController : NSObject
+ (instancetype)shared;
- (void)attach;
- (void)togglePanel;
- (void)syncSwitches;
@end

@interface ZakaMenuController ()
- (UIWindow *)findWindow;
- (void)onPan:(UIPanGestureRecognizer *)g;
- (UISwitch *)sw:(CGFloat)y on:(BOOL)on tag:(NSInteger)tag;
- (UILabel *)row:(NSString *)txt y:(CGFloat)y;
- (void)buildPanel;
- (void)onSwitch:(UISwitch *)s;
- (void)onMul:(UIButton *)b;
@end

@implementation ZakaMenuController

+ (instancetype)shared {
    static ZakaMenuController *s = nil;
    if (!s) s = [ZakaMenuController new];
    return s;
}

- (UIWindow *)findWindow {
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)sc;
        for (UIWindow *w in ws.windows) if (w.isKeyWindow) return w;
        if (ws.windows.count) return ws.windows.firstObject;
    }
    return nil;
}

- (void)attach {
    if (g_fab && g_fab.superview) { [g_fab.superview bringSubviewToFront:g_fab]; return; }
    
    // Tạo một UIWindow mới tinh, đè lên trên cùng
    if (!g_win) {
        g_win = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        g_win.windowLevel = UIWindowLevelAlert + 1; // Đảm bảo luôn nổi lên trên
        g_win.backgroundColor = [UIColor clearColor];
        g_win.rootViewController = [[UIViewController alloc] init];
        g_win.rootViewController.view.backgroundColor = [UIColor clearColor];
        [g_win makeKeyAndVisible];
    }
    
    CGRect b = g_win.bounds;
    if (!g_fab) {
        g_fab = [UIButton buttonWithType:UIButtonTypeCustom];
        g_fab.frame = CGRectMake(b.size.width - 62, 120, 46, 46);
        g_fab.layer.cornerRadius = 23;
        g_fab.layer.borderWidth = 1.2;
        g_fab.layer.borderColor = [UIColor colorWithRed:0.15 green:0.85 blue:0.75 alpha:1].CGColor;
        g_fab.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
        g_fab.titleLabel.font = [UIFont boldSystemFontOfSize:20];
        [g_fab setTitle:@"E" forState:UIControlStateNormal];
        [g_fab setTitleColor:[UIColor colorWithRed:0.15 green:0.85 blue:0.75 alpha:1] forState:UIControlStateNormal];
        [g_fab addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
        [g_fab addGestureRecognizer:pan];
    }
    
    [g_win.rootViewController.view addSubview:g_fab];
    [g_win.rootViewController.view bringSubviewToFront:g_fab];
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    CGPoint t = [g translationInView:v.superview];
    v.center = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    [g setTranslation:CGPointZero inView:v.superview];
}

- (UISwitch *)sw:(CGFloat)y on:(BOOL)on tag:(NSInteger)tag {
    UISwitch *s = [[UISwitch alloc] initWithFrame:CGRectMake(196, y, 51, 31)];
    s.on = on; s.tag = tag; s.transform = CGAffineTransformMakeScale(0.82, 0.82);
    [s addTarget:self action:@selector(onSwitch:) forControlEvents:UIControlEventValueChanged];
    return s;
}

- (UILabel *)row:(NSString *)txt y:(CGFloat)y {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 180, 31)];
    l.text = txt; l.font = [UIFont systemFontOfSize:14]; l.textColor = UIColor.whiteColor;
    return l;
}

- (void)buildPanel {
    UIWindow *w = g_win;
    if (!w) return;
    CGFloat W = 264, H = 312;
    g_panel = [[UIView alloc] initWithFrame:CGRectMake((w.bounds.size.width - W) / 2, 140, W, H)];
    g_panel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.95];
    g_panel.layer.cornerRadius = 14;
    g_panel.layer.borderWidth = 1;
    g_panel.layer.borderColor = [UIColor colorWithRed:0.15 green:0.85 blue:0.75 alpha:0.8].CGColor;
    g_panel.hidden = YES;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 10, W, 24)];
    title.text = @"EMPTY"; title.textAlignment = NSTextAlignmentCenter;
    title.font = [UIFont boldSystemFontOfSize:17]; title.textColor = UIColor.whiteColor;
    [g_panel addSubview:title];

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(0, 34, W, 16)];
    sub.text = @"Mercs of Vanta 4.054"; sub.textAlignment = NSTextAlignmentCenter;
    sub.font = [UIFont systemFontOfSize:11]; sub.textColor = [UIColor lightGrayColor];
    [g_panel addSubview:sub];

    g_swGod  = [self sw:62  on:g_GodMode tag:1];
    g_swDmg  = [self sw:100 on:g_DamageHack tag:2];
    g_swKill = [self sw:138 on:g_SpeedHack tag:3]; 
    g_swDbg  = [self sw:176 on:g_AttackSpeedHack tag:4];
    
    [g_panel addSubview:[self row:@"God mode"          y:62]];
    [g_panel addSubview:[self row:@"Damage Hack"       y:100]];
    [g_panel addSubview:[self row:@"Speed & Slow"      y:138]];
    [g_panel addSubview:[self row:@"Attack Speed x3"   y:176]];
    [g_panel addSubview:g_swGod]; [g_panel addSubview:g_swDmg];
    [g_panel addSubview:g_swKill]; [g_panel addSubview:g_swDbg];

    UIButton *mul = [UIButton buttonWithType:UIButtonTypeSystem];
    mul.frame = CGRectMake(16, 214, W - 32, 26);
    mul.titleLabel.font = [UIFont systemFontOfSize:12];
    [mul setTitle:[NSString stringWithFormat:@"He so damage: x%.0f  (bam de doi)", g_DamageMul]
         forState:UIControlStateNormal];
    [mul addTarget:self action:@selector(onMul:) forControlEvents:UIControlEventTouchUpInside];
    mul.tag = 1001;
    [g_panel addSubview:mul];
    g_mulBtn = mul;

    g_lblState = [[UILabel alloc] initWithFrame:CGRectMake(16, 240, W - 32, 34)];
    g_lblState.numberOfLines = 2;
    g_lblState.font = [UIFont systemFontOfSize:11];
    g_lblState.textColor = [UIColor colorWithRed:0.5 green:0.95 blue:0.8 alpha:1];
    [g_panel addSubview:g_lblState];

    UILabel *cre = [[UILabel alloc] initWithFrame:CGRectMake(0, H - 26, W, 18)];
    cre.text = @"Cre : Telegram @ipkill_21"; cre.textAlignment = NSTextAlignmentCenter;
    cre.font = [UIFont systemFontOfSize:11]; cre.textColor = [UIColor lightGrayColor];
    [g_panel addSubview:cre];

   [g_win.rootViewController.view addSubview:g_panel];
}

- (void)togglePanel {
    if (!g_panel) [self buildPanel];
    g_panel.hidden = !g_panel.hidden;
    if (!g_panel.hidden) { [g_panel.superview bringSubviewToFront:g_panel]; [self syncSwitches]; }
}

- (void)syncSwitches {
    g_swGod.on = g_GodMode; g_swDmg.on = g_DamageHack;
    g_swKill.on = g_SpeedHack; g_swDbg.on = g_AttackSpeedHack;
    g_lblState.text = [NSString stringWithFormat:@"hooks: %d  |  %s", ZakaHookCount(), ZakaLastError()];
}

- (void)onMul:(UIButton *)b {
    static const float vals[] = { 2, 5, 10, 25, 50, 100, 500 };
    int i = 0;
    for (int k = 0; k < 7; k++) if (fabsf(vals[k] - g_DamageMul) < 0.01f) { i = (k + 1) % 7; break; }
    g_DamageMul = vals[i];
    [b setTitle:[NSString stringWithFormat:@"He so damage: x%.0f  (bam de doi)", g_DamageMul]
       forState:UIControlStateNormal];
}

- (void)onSwitch:(UISwitch *)s {
    switch (s.tag) {
        case 1: g_GodMode = s.isOn; break;
        case 2: g_DamageHack = s.isOn; break;
        case 3: g_SpeedHack = s.isOn; break;
        case 4: g_AttackSpeedHack = s.isOn; break;
    }
    [self syncSwitches];
}
@end

%ctor {
    @autoreleasepool {
        ZakaLog(@"[v1] loaded. Waiting for Unity...");
        
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            ZakaLog(@"[v1] Base Unity now: 0x%lx", ZakaUnityBase());
            void *pt = dlsym(RTLD_DEFAULT, "ptrace");
            if (pt) MSHookFunction(pt, (void *)hk_ptrace, (void **)&orig_ptrace);
            ZakaCoreStart();
            [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
                [[ZakaMenuController shared] attach];
            }];
        });
    }
}
