#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <math.h>
#import <stdarg.h>

#include "src/ZakaCore.h"

#define ZAKA_BUILTIN_MENU 1
#define ZAKA_MENU_TITLE @"EMPTY"
#define ZAKA_MENU_CRE @"Cre : Telegram @ipkill_21"

static void ZakaLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[Zaka] %@", msg);
    @autoreleasepool {
        NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
        if (documents.length == 0) return;
        NSString *directory = [documents stringByAppendingPathComponent:@"ZakaMenu"];
        NSString *path = [directory stringByAppendingPathComponent:@"zaka.log"];
        NSError *error = nil;
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&error];
        if (error) NSLog(@"[Zaka] log directory error: %@", error);
        NSData *data = [[msg stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
        if (handle) {
            @try { [handle seekToEndOfFile]; [handle writeData:data]; }
            @catch (NSException *exception) { NSLog(@"[Zaka] log write exception: %@", exception); }
            @finally { [handle closeFile]; }
        } else {
            [data writeToFile:path options:NSDataWritingAtomic error:&error];
            if (error) NSLog(@"[Zaka] log file error: %@", error);
        }
    }
}

#if ZAKA_BUILTIN_MENU
static UIWindow *g_win;
static UIView *g_panel;
static UIButton *g_fab;
static UILabel *g_diagLabel;
static UISwitch *g_swGod, *g_swDamage, *g_swKill, *g_swMove, *g_swAttack;
static UILabel *g_lblState;
static UIButton *g_damageButton, *g_moveButton, *g_attackButton;
static NSInteger g_attachAttempts = 0;

@interface ZakaMenuController : NSObject
+ (instancetype)shared;
- (void)attach;
- (void)showLoadConfirmation;
- (void)togglePanel;
- (void)syncSwitches;
@end

@interface ZakaMenuController ()
- (UIWindow *)findWindow;
- (void)onPan:(UIPanGestureRecognizer *)gesture;
- (UISwitch *)makeSwitch:(CGFloat)y enabled:(BOOL)enabled tag:(NSInteger)tag;
- (UILabel *)makeRow:(NSString *)title y:(CGFloat)y;
- (void)buildPanel;
- (void)onSwitch:(UISwitch *)sender;
- (void)onMultiplier:(UIButton *)sender;
@end

@implementation ZakaMenuController


- (void)showLoadConfirmation {
    // Keep this diagnostic independent of UIAlertController: Unity games may
    // not have a presentation controller that can safely display an alert.
    ZakaLog(@"[diagnostic] constructor executed; waiting for a visible Unity window");
    [self attach];
}

+ (instancetype)shared {
    static ZakaMenuController *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [ZakaMenuController new];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:instance selector:@selector(attach)
                       name:UIApplicationDidBecomeActiveNotification object:nil];
        [center addObserver:instance selector:@selector(attach)
                       name:UIWindowDidBecomeVisibleNotification object:nil];
    });
    return instance;
}

- (UIWindow *)findWindow {
    UIApplication *application = UIApplication.sharedApplication;
    for (UIScene *scene in application.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.windows.count > 0) {
            UIWindow *candidate = windowScene.windows.firstObject;
            ZakaLog(@"[ui] scene=%@ state=%ld windows=%lu first=%@ hidden=%d alpha=%.2f key=%d",
                    NSStringFromClass(scene.class), (long)windowScene.activationState,
                    (unsigned long)windowScene.windows.count,
                    NSStringFromClass(candidate.class), candidate.hidden,
                    candidate.alpha, candidate.isKeyWindow);
            return candidate;
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (application.windows.count > 0) {
        UIWindow *candidate = application.windows.firstObject;
        ZakaLog(@"[ui] legacy windows fallback: count=%lu first=%@ hidden=%d alpha=%.2f key=%d",
                (unsigned long)application.windows.count,
                NSStringFromClass(candidate.class), candidate.hidden,
                candidate.alpha, candidate.isKeyWindow);
        return candidate;
    }
#pragma clang diagnostic pop
    ZakaLog(@"[ui] no UIWindow found: scenes=%lu legacyWindows=%lu",
            (unsigned long)application.connectedScenes.count,
            (unsigned long)application.windows.count);
    return nil;
}

- (void)attach {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self attach]; });
        return;
    }
    ZakaLog(@"[ui] attach entered on main thread; attempt=%ld", (long)g_attachAttempts + 1);
    UIWindow *window = [self findWindow];
    if (!window) {
        if (g_attachAttempts++ < 120) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [self attach]; });
        }
        ZakaLog(@"[ui] no visible app window yet (attempt %ld)", (long)g_attachAttempts);
        return;
    }
    if (g_win != window) {
        ZakaLog(@"[ui] selected window changed: %@ -> %@",
                g_win ? NSStringFromClass(g_win.class) : @"(nil)",
                NSStringFromClass(window.class));
    }
    g_win = window;
    if (!g_diagLabel) {
        g_diagLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 48, 260, 28)];
        g_diagLabel.backgroundColor = [UIColor colorWithRed:0 green:0.35 blue:0.12 alpha:0.88];
        g_diagLabel.textColor = UIColor.whiteColor;
        g_diagLabel.font = [UIFont boldSystemFontOfSize:11];
        g_diagLabel.textAlignment = NSTextAlignmentCenter;
        g_diagLabel.layer.cornerRadius = 6;
        g_diagLabel.layer.masksToBounds = YES;
        g_diagLabel.text = @"ZAKA LOADED | WINDOW FOUND";
        g_diagLabel.userInteractionEnabled = NO;
    }
    if (g_diagLabel.superview != window) {
        [g_diagLabel removeFromSuperview];
        [window addSubview:g_diagLabel];
    }
    g_diagLabel.frame = CGRectMake(12, 48, MIN(260, MAX(180, window.bounds.size.width - 24)), 28);
    [window bringSubviewToFront:g_diagLabel];
    ZakaLog(@"[ui] diagnostic label attached; bounds=%.1fx%.1f", window.bounds.size.width, window.bounds.size.height);
    if (g_fab.superview != window) {
        [g_fab removeFromSuperview];
    } else {
        [window bringSubviewToFront:g_fab];
        ZakaLog(@"[ui] E already attached; brought to front");
        return;
    }
    if (!g_fab) {
        CGRect bounds = window.bounds;
        g_fab = [UIButton buttonWithType:UIButtonTypeCustom];
        g_fab.frame = CGRectMake(bounds.size.width - 62, 120, 46, 46);
        g_fab.layer.cornerRadius = 23;
        g_fab.layer.borderWidth = 1.2;
        g_fab.layer.borderColor = [UIColor colorWithRed:0.15 green:0.85 blue:0.75 alpha:1].CGColor;
        g_fab.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
        g_fab.titleLabel.font = [UIFont boldSystemFontOfSize:20];
        [g_fab setTitle:@"E" forState:UIControlStateNormal];
        [g_fab setTitleColor:[UIColor colorWithRed:0.15 green:0.95 blue:0.8 alpha:1] forState:UIControlStateNormal];
        [g_fab addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
        [g_fab addGestureRecognizer:pan];
    }
    [window addSubview:g_fab];
    ZakaLog(@"[ui] addSubview(E) completed; E.superview=%@", NSStringFromClass(g_fab.superview.class));
    g_fab.layer.zPosition = 1000000;
    [window bringSubviewToFront:g_fab];
    ZakaLog(@"[ui] E button attached to window: %@ (level %.1f)", NSStringFromClass(window.class), window.windowLevel);
}

- (void)onPan:(UIPanGestureRecognizer *)gesture {
    UIView *view = gesture.view;
    CGPoint translation = [gesture translationInView:view.superview];
    view.center = CGPointMake(view.center.x + translation.x, view.center.y + translation.y);
    [gesture setTranslation:CGPointZero inView:view.superview];
}

- (UISwitch *)makeSwitch:(CGFloat)y enabled:(BOOL)enabled tag:(NSInteger)tag {
    UISwitch *control = [[UISwitch alloc] initWithFrame:CGRectMake(218, y, 51, 31)];
    control.on = enabled;
    control.tag = tag;
    control.transform = CGAffineTransformMakeScale(0.82, 0.82);
    [control addTarget:self action:@selector(onSwitch:) forControlEvents:UIControlEventValueChanged];
    return control;
}

- (UILabel *)makeRow:(NSString *)title y:(CGFloat)y {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 194, 31)];
    label.text = title;
    label.font = [UIFont systemFontOfSize:13];
    label.textColor = UIColor.whiteColor;
    return label;
}

- (UIButton *)makeValueButton:(NSString *)title y:(CGFloat)y {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(14, y, 256, 25);
    button.titleLabel.font = [UIFont systemFontOfSize:12];
    [button setTitle:title forState:UIControlStateNormal];
    [button addTarget:self action:@selector(onMultiplier:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)buildPanel {
    if (!g_win || g_panel) return;
    CGFloat width = 284, height = 382;
    g_panel = [[UIView alloc] initWithFrame:CGRectMake((g_win.bounds.size.width - width) / 2, 125, width, height)];
    g_panel.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.96];
    g_panel.layer.cornerRadius = 14;
    g_panel.layer.borderWidth = 1;
    g_panel.layer.borderColor = [UIColor colorWithRed:0.15 green:0.85 blue:0.75 alpha:0.85].CGColor;
    g_panel.hidden = YES;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 9, width, 24)];
    title.text = ZAKA_MENU_TITLE;
    title.textAlignment = NSTextAlignmentCenter;
    title.font = [UIFont boldSystemFontOfSize:17];
    title.textColor = UIColor.whiteColor;
    [g_panel addSubview:title];

    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(0, 32, width, 17)];
    subtitle.text = @"Mercs of Vanta | Unity IL2CPP";
    subtitle.textAlignment = NSTextAlignmentCenter;
    subtitle.font = [UIFont systemFontOfSize:10];
    subtitle.textColor = UIColor.lightGrayColor;
    [g_panel addSubview:subtitle];

    g_swGod = [self makeSwitch:58 enabled:g_GodMode tag:1];
    g_swDamage = [self makeSwitch:96 enabled:g_DamageHack tag:2];
    g_swKill = [self makeSwitch:134 enabled:g_InstantKill tag:3];
    g_swMove = [self makeSwitch:172 enabled:g_MoveSpeedHack tag:4];
    g_swAttack = [self makeSwitch:210 enabled:g_AttackSpeedHack tag:5];

    [g_panel addSubview:[self makeRow:@"God mode" y:58]];
    [g_panel addSubview:[self makeRow:@"Damage multiplier" y:96]];
    [g_panel addSubview:[self makeRow:@"One-hit kill" y:134]];
    [g_panel addSubview:[self makeRow:@"Movement speed" y:172]];
    [g_panel addSubview:[self makeRow:@"Attack speed" y:210]];
    for (UISwitch *control in @[g_swGod, g_swDamage, g_swKill, g_swMove, g_swAttack])
        [g_panel addSubview:control];

    g_damageButton = [self makeValueButton:@"" y:248];
    g_damageButton.tag = 101;
    g_moveButton = [self makeValueButton:@"" y:274];
    g_moveButton.tag = 102;
    g_attackButton = [self makeValueButton:@"" y:300];
    g_attackButton.tag = 103;
    [g_panel addSubview:g_damageButton];
    [g_panel addSubview:g_moveButton];
    [g_panel addSubview:g_attackButton];

    g_lblState = [[UILabel alloc] initWithFrame:CGRectMake(14, 329, width - 28, 35)];
    g_lblState.numberOfLines = 2;
    g_lblState.font = [UIFont systemFontOfSize:10];
    g_lblState.textColor = [UIColor colorWithRed:0.5 green:0.95 blue:0.8 alpha:1];
    [g_panel addSubview:g_lblState];

    UILabel *credit = [[UILabel alloc] initWithFrame:CGRectMake(0, height - 20, width, 14)];
    credit.text = ZAKA_MENU_CRE;
    credit.textAlignment = NSTextAlignmentCenter;
    credit.font = [UIFont systemFontOfSize:10];
    credit.textColor = UIColor.lightGrayColor;
    [g_panel addSubview:credit];

    [g_win addSubview:g_panel];
    [self syncSwitches];
}

- (void)togglePanel {
    if (!g_panel) [self buildPanel];
    if (!g_panel) return;
    g_panel.hidden = !g_panel.hidden;
    if (!g_panel.hidden) {
        [g_panel.superview bringSubviewToFront:g_panel];
        [self syncSwitches];
    }
}

- (void)syncSwitches {
    if (g_swGod) g_swGod.on = g_GodMode;
    if (g_swDamage) g_swDamage.on = g_DamageHack;
    if (g_swKill) g_swKill.on = g_InstantKill;
    if (g_swMove) g_swMove.on = g_MoveSpeedHack;
    if (g_swAttack) g_swAttack.on = g_AttackSpeedHack;

    if (g_damageButton)
        [g_damageButton setTitle:[NSString stringWithFormat:@"Damage multiplier: x%.0f  (tap)", g_DamageMul]
                        forState:UIControlStateNormal];
    if (g_moveButton)
        [g_moveButton setTitle:[NSString stringWithFormat:@"Movement multiplier: x%.1f  (tap)", g_MoveSpeedMul]
                      forState:UIControlStateNormal];
    if (g_attackButton)
        [g_attackButton setTitle:[NSString stringWithFormat:@"Attack multiplier: x%.1f  (tap)", g_AttackSpeedMul]
                        forState:UIControlStateNormal];
    if (g_lblState)
        g_lblState.text = [NSString stringWithFormat:@"Hooks: %d | %s", ZakaHookCount(), ZakaLastError()];
}

- (void)onMultiplier:(UIButton *)button {
    if (button.tag == 101) {
        static const float values[] = {2, 5, 10, 25, 50, 100, 500};
        int index = 0;
        for (int i = 0; i < 7; i++)
            if (fabsf(values[i] - g_DamageMul) < 0.01f) { index = (i + 1) % 7; break; }
        g_DamageMul = values[index];
    } else if (button.tag == 102) {
        static const float values[] = {1.5f, 2.0f, 3.0f, 5.0f, 8.0f};
        int index = 0;
        for (int i = 0; i < 5; i++)
            if (fabsf(values[i] - g_MoveSpeedMul) < 0.01f) { index = (i + 1) % 5; break; }
        g_MoveSpeedMul = values[index];
    } else if (button.tag == 103) {
        static const float values[] = {1.5f, 2.0f, 3.0f, 5.0f, 8.0f};
        int index = 0;
        for (int i = 0; i < 5; i++)
            if (fabsf(values[i] - g_AttackSpeedMul) < 0.01f) { index = (i + 1) % 5; break; }
        g_AttackSpeedMul = values[index];
    }
    [self syncSwitches];
}

- (void)onSwitch:(UISwitch *)sender {
    switch (sender.tag) {
        case 1: g_GodMode = sender.isOn; break;
        case 2: g_DamageHack = sender.isOn; break;
        case 3: g_InstantKill = sender.isOn; break;
        case 4: g_MoveSpeedHack = sender.isOn; break;
        case 5: g_AttackSpeedHack = sender.isOn; break;
        default: break;
    }
    [self syncSwitches];
}
@end
#endif

%ctor {
    @autoreleasepool {
        ZakaLog(@"[Zaka] loaded; waiting for Unity");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            ZakaLog(@"[Zaka] UnityFramework base: 0x%lx", ZakaUnityBase());
            ZakaCoreStart();
#if ZAKA_BUILTIN_MENU
            [[ZakaMenuController shared] showLoadConfirmation];
            [[ZakaMenuController shared] attach];
            // Keep checking briefly because Unity can replace/create its
            // presentation window after the initial launch sequence.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [[ZakaMenuController shared] attach];
            });
#endif
        });
    }
}
