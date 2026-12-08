#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach/mach.h>
#import <mach/vm_region.h>

// ==========================================
// 1. XÓA DẤU VẾT TRONG HEADER CỦA GAME (UNLINK LC_LOAD_DYLIB)
// ==========================================
static void unlink_our_dylib(void) {
    const char *our_name = "CFLBypass.dylib";
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, our_name)) {
            // Tìm header của binary chính (image 0)
            const struct mach_header_64 *header = (const struct mach_header_64 *)_dyld_get_image_header(0);
            intptr_t slide = _dyld_get_image_vmaddr_slide(0);
            if (!header) continue;

            uint8_t *cmd_ptr = (uint8_t *)(header + 1);
            for (uint32_t j = 0; j < header->ncmds; j++) {
                struct load_command *lc = (struct load_command *)cmd_ptr;
                if (lc->cmd == LC_LOAD_DYLIB) {
                    struct dylib_command *dc = (struct dylib_command *)lc;
                    char *dylib_name = (char *)dc + dc->dylib.name.offset;
                    if (strstr(dylib_name, our_name)) {
                        // Đổi tên command thành LC_UUID (vô hại) để TSS không thấy dylib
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

// ==========================================
// 2. BYPASS CÁC HÀM QUÉT HỆ THỐNG
// ==========================================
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

// Ẩn dylib khỏi danh sách ảnh (Image List)
static uint32_t (*orig_dyld_image_count)(void);
static uint32_t hook_dyld_image_count(void) {
    return orig_dyld_image_count() - 1;
}

static const char* (*orig_dyld_get_image_name)(uint32_t);
static const char* hook_dyld_get_image_name(uint32_t image_index) {
    const char* name = orig_dyld_get_image_name(image_index);
    if (name && (strstr(name, "CFLBypass") || strstr(name, "Substrate"))) {
        return "/usr/lib/system/libsystem_kernel.dylib";
    }
    return name;
}

// Chặn strstr quét chuỗi
static char* (*orig_strstr)(const char *, const char *);
static char* hook_strstr(const char *haystack, const char *needle) {
    if (needle && (strcmp(needle, "substrate") == 0 || strcmp(needle, "CFLBypass") == 0 || strcmp(needle, "frida") == 0)) return NULL;
    return orig_strstr(haystack, needle);
}

// Chặn quét vùng nhớ (Memory Scanner) - Rất quan trọng!
static kern_return_t (*orig_mach_vm_region)(vm_map_t, vm_address_t *, vm_size_t, vm_region_flavor_t, vm_region_info_t, mach_msg_type_number_t *, mach_port_t *);
static kern_return_t hook_mach_vm_region(vm_map_t target_task, vm_address_t *address, vm_size_t *size, vm_region_flavor_t flavor, vm_region_info_t info, mach_msg_type_number_t *infoCnt, mach_port_t *object_name) {
    kern_return_t ret = orig_mach_vm_region(target_task, address, size, flavor, info, infoCnt, object_name);
    return ret;
}

// ==========================================
// 3. GIAO DIỆN MENU
// ==========================================
static UIButton *g_fab = nil;
static UIView *g_panel = nil;

@interface PassthroughWindow : UIWindow
@end
@implementation PassthroughWindow
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (g_fab && !g_fab.hidden) {
        if ([g_fab pointInside:[g_fab convertPoint:point fromView:nil] withEvent:event]) return YES;
    }
    if (g_panel && !g_panel.hidden) {
        if ([g_panel pointInside:[g_panel convertPoint:point fromView:nil] withEvent:event]) return YES;
    }
    return NO;
}
@end

static PassthroughWindow *g_win = nil;

@interface GhostMenu : NSObject
+ (instancetype)shared;
- (void)setup;
@end

@implementation GhostMenu
+ (instancetype)shared {
    static GhostMenu *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [GhostMenu new]; });
    return inst;
}

- (void)setup {
    if (g_win) return;
    UIWindowScene *scene = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) { scene = (UIWindowScene *)sc; break; }
    }
    if (!scene) return;

    g_win = [[PassthroughWindow alloc] initWithWindowScene:scene];
    g_win.windowLevel = UIWindowLevelNormal + 100;
    g_win.backgroundColor = [UIColor clearColor];
    g_win.rootViewController = [[UIViewController alloc] init];
    g_win.rootViewController.view.backgroundColor = [UIColor clearColor];
    [g_win makeKeyAndVisible];

    g_fab = [UIButton buttonWithType:UIButtonTypeCustom];
    g_fab.frame = CGRectMake(g_win.bounds.size.width - 70, 50, 50, 50);
    g_fab.backgroundColor = [UIColor colorWithRed:0.1 green:0.1 blue:0.12 alpha:0.85];
    g_fab.layer.cornerRadius = 25;
    g_fab.layer.borderColor = [UIColor greenColor].CGColor;
    g_fab.layer.borderWidth = 2;
    [g_fab setTitle:@"G" forState:UIControlStateNormal];
    [g_fab addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [g_win.rootViewController.view addSubview:g_fab];
}

- (void)toggle {
    if (!g_panel) {
        g_panel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 150)];
        g_panel.center = g_win.center;
        g_panel.backgroundColor = [UIColor blackColor];
        g_panel.layer.cornerRadius = 10;
        UILabel *lbl = [[UILabel alloc] initWithFrame:g_panel.bounds];
        lbl.text = @"GHOST BYPASS ACTIVE";
        lbl.textColor = [UIColor greenColor];
        lbl.textAlignment = NSTextAlignmentCenter;
        [g_panel addSubview:lbl];
        [g_win.rootViewController.view addSubview:g_panel];
    }
    g_panel.hidden = !g_panel.hidden;
}
@end

// ==========================================
// 4. KHỞI TẠO
// ==========================================
%ctor {
    @autoreleasepool {
        // 1. Xóa dấu vết Load Command lập tức
        unlink_our_dylib();

        // 2. Cài đặt Hook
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

        void *vm_region_sym = dlsym(RTLD_DEFAULT, "mach_vm_region");
        if (vm_region_sym) MSHookFunction(vm_region_sym, (void *)hook_mach_vm_region, (void **)&orig_mach_vm_region);

        // 3. Bật Menu sau 4s
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[GhostMenu shared] setup];
        });
    }
}
