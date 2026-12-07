#include "ZakaCore.h"
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <pthread.h>
#include <unistd.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>

extern "C" void MSHookFunction(void *symbol, void *replace, void **result);

/* --- Globals --- */
bool  g_GodMode = false;
bool  g_DamageHack = false;
bool  g_InstantKill = false;
bool  g_SpeedHack = false;
bool  g_AttackSpeedHack = false;
bool  g_BypassAntiDebug = true;
float g_DamageMul = 10.0f;

static int   g_hooked = 0;
static char  g_err[256] = "chua chay";
const char *ZakaLastError(void) { return g_err; }
int ZakaHookCount(void) { return g_hooked; }

/* --- IL2CPP API --- */
typedef struct Il2CppDomain   Il2CppDomain;
typedef struct Il2CppAssembly Il2CppAssembly;
typedef struct Il2CppImage    Il2CppImage;
typedef struct Il2CppClass    Il2CppClass;
typedef struct MethodInfo     MethodInfo;

static Il2CppDomain  *(*p_domain_get)(void);
static const Il2CppAssembly **(*p_domain_get_assemblies)(const Il2CppDomain *, size_t *);
static const Il2CppImage *(*p_assembly_get_image)(const Il2CppAssembly *);
static Il2CppClass *(*p_class_from_name)(const Il2CppImage *, const char *, const char *);
static const MethodInfo *(*p_class_get_methods)(Il2CppClass *, void **);
static const char *(*p_method_get_name)(const MethodInfo *);
static unsigned int (*p_method_get_param_count)(const MethodInfo *);

static int ResolveApi(void) {
    p_domain_get           = (Il2CppDomain *(*)(void))dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
    p_domain_get_assemblies= (const Il2CppAssembly **(*)(const Il2CppDomain *, size_t *))dlsym(RTLD_DEFAULT, "il2cpp_domain_get_assemblies");
    p_assembly_get_image   = (const Il2CppImage *(*)(const Il2CppAssembly *))dlsym(RTLD_DEFAULT, "il2cpp_assembly_get_image");
    p_class_from_name      = (Il2CppClass *(*)(const Il2CppImage *, const char *, const char *))dlsym(RTLD_DEFAULT, "il2cpp_class_from_name");
    p_class_get_methods    = (const MethodInfo *(*)(Il2CppClass *, void **))dlsym(RTLD_DEFAULT, "il2cpp_class_get_methods");
    p_method_get_name      = (const char *(*)(const MethodInfo *))dlsym(RTLD_DEFAULT, "il2cpp_method_get_name");
    p_method_get_param_count = (unsigned int (*)(const MethodInfo *))dlsym(RTLD_DEFAULT, "il2cpp_method_get_param_count");
    return (p_domain_get && p_domain_get_assemblies && p_class_from_name && p_class_get_methods) ? 1 : 0;
}

unsigned long ZakaUnityBase(void) {
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (nm && strstr(nm, "UnityFramework")) {
            return (unsigned long)(uintptr_t)_dyld_get_image_header(i);
        }
    }
    return 0;
}

void *ZakaRva(unsigned int rva) {
    unsigned long b = ZakaUnityBase();
    return b ? (void *)(uintptr_t)(b + rva) : NULL;
}

/* --- Speed & Attack Speed Hooks --- */
static void (*orig_HeroSpeed)(void* instance, float speed);
static void hook_HeroSpeed(void* instance, float speed) {
    (void)hook_HeroSpeed;
    if (g_SpeedHack && instance != NULL) speed *= 3.0f;
    orig_HeroSpeed(instance, speed);
}

static void (*orig_QuaiSpeed)(void* instance, float speed);
static void hook_QuaiSpeed(void* instance, float speed) {
    (void)hook_QuaiSpeed;
    if (g_SpeedHack && instance != NULL) speed *= 0.5f;
    orig_QuaiSpeed(instance, speed);
}

static void (*orig_CapNhatTocDo)(void* instance, float chiSo);
static void hook_CapNhatTocDo(void* instance, float chiSo) {
    (void)hook_CapNhatTocDo;
    if (g_SpeedHack && instance != NULL) chiSo *= 3.0f;
    orig_CapNhatTocDo(instance, chiSo);
}

static void (*orig_AttackSpeed)(void* instance, float heSo);
static void hook_AttackSpeed(void* instance, float heSo) {
    (void)hook_AttackSpeed;
    if (g_AttackSpeedHack && instance != NULL) heSo *= 3.0f;
    orig_AttackSpeed(instance, heSo);
}

/* --- Damage & God Mode Hooks --- */
#define MAXSLOT 8

static void (*orig_dmg[MAXSLOT])(void *, float, void *, void *, void *);
static float ScaleIncoming(float d) {
    if (g_InstantKill) return 1.0e9f;
    if (g_DamageHack)  return d * g_DamageMul;
    return d;
}

#define DEF_DMG_HOOK(i) \
    static void hk_dmg##i(void *s, float d, void *a, void *b, void *c) { \
        orig_dmg[i](s, ScaleIncoming(d), a, b, c); \
    }
DEF_DMG_HOOK(0) DEF_DMG_HOOK(1) DEF_DMG_HOOK(2) DEF_DMG_HOOK(3)
DEF_DMG_HOOK(4) DEF_DMG_HOOK(5) DEF_DMG_HOOK(6) DEF_DMG_HOOK(7)

static void (*orig_god[MAXSLOT])(void *, float, void *, void *, void *);
#define DEF_GOD_HOOK(i) \
    static void hk_god##i(void *s, float d, void *a, void *b, void *c) { \
        orig_god[i](s, g_GodMode ? 0.0f : d, a, b, c); \
    }
DEF_GOD_HOOK(0) DEF_GOD_HOOK(1) DEF_GOD_HOOK(2) DEF_GOD_HOOK(3)
DEF_GOD_HOOK(4) DEF_GOD_HOOK(5) DEF_GOD_HOOK(6) DEF_GOD_HOOK(7)

static void *dmg_replace[MAXSLOT] = { (void *)hk_dmg0, (void *)hk_dmg1, (void *)hk_dmg2, (void *)hk_dmg3, (void *)hk_dmg4, (void *)hk_dmg5, (void *)hk_dmg6, (void *)hk_dmg7 };
static void *god_replace[MAXSLOT] = { (void *)hk_god0, (void *)hk_god1, (void *)hk_god2, (void *)hk_god3, (void *)hk_god4, (void *)hk_god5, (void *)hk_god6, (void *)hk_god7 };

/* --- Targets --- */
typedef struct { const char *cls; const char *meth; int god; } ZakaTarget;
static const ZakaTarget kTargets[] = {
    { "QuaiGameplay", "NhanSatThuong", 0 },
    { "HeroChiSoGameplay", "NhanSatThuong", 1 },
    { "LinhDanhThueChiSoGameplay", "NhanSatThuong", 1 }
};

static Il2CppClass *FindClass(Il2CppDomain *dom, const char *ns, const char *name) {
    size_t cnt = 0;
    const Il2CppAssembly **asms = p_domain_get_assemblies(dom, &cnt);
    if (!asms) return NULL;
    for (size_t i = 0; i < cnt; i++) {
        const Il2CppImage *img = p_assembly_get_image(asms[i]);
        if (!img) continue;
        Il2CppClass *k = p_class_from_name(img, ns, name);
        if (k) return k;
    }
    return NULL;
}

static int HookAllOverloads(Il2CppClass *k, const char *meth, void **replaceTab, void **origTab, int *slot) {
    int installed = 0;
    void *iter = NULL;
    const MethodInfo *m = NULL;
    while ((m = p_class_get_methods(k, &iter)) != NULL) {
        if (strcmp(p_method_get_name(m), meth) != 0) continue;
        if (p_method_get_param_count(m) < 1) continue;
        void *fn = *(void **)m;
        if (!fn) continue;
        if (*slot >= MAXSLOT) break;
        MSHookFunction(fn, replaceTab[*slot], &origTab[*slot]);
        (*slot)++;
        installed++;
    }
    return installed;
}

static void InstallHooks(void) {
    Il2CppDomain *dom = p_domain_get();
    if (!dom) return;
    int slotDmg = 0, slotGod = 0, total = 0;
    
    // 1. Damage & God Mode
    for (unsigned i = 0; i < sizeof(kTargets) / sizeof(kTargets[0]); i++) {
        Il2CppClass *k = FindClass(dom, "", kTargets[i].cls);
        if (!k) continue;
        int n = kTargets[i].god
              ? HookAllOverloads(k, kTargets[i].meth, god_replace, (void **)orig_god, &slotGod)
              : HookAllOverloads(k, kTargets[i].meth, dmg_replace, (void **)orig_dmg, &slotDmg);
        total += n;
    }

    // 2. Speed Hack (Tìm hàm GanSpeed của Hero bằng tên)
    Il2CppClass *heroClass = FindClass(dom, "", "HeroChiSoGameplay");
    if (heroClass) {
        void *iter = NULL;
        const MethodInfo *m = NULL;
        while ((m = p_class_get_methods(heroClass, &iter)) != NULL) {
            const char *name = p_method_get_name(m);
            if (strcmp(name, "GanSpeed") == 0) {
                void *fn = *(void **)m;
                if (fn) {
                    MSHookFunction(fn, (void *)hook_HeroSpeed, (void **)&orig_HeroSpeed);
                    total++;
                }
            } else if (strcmp(name, "DatHeSoTocDoAnimationTanCong") == 0) {
                void *fn = *(void **)m;
                if (fn) {
                    MSHookFunction(fn, (void *)hook_AttackSpeed, (void **)&orig_AttackSpeed);
                    total++;
                }
            }
        }
    }

    // 3. Slow Quái (Tìm hàm GanSpeed của Quái bằng tên)
    Il2CppClass *quaiClass = FindClass(dom, "", "QuaiGameplay");
    if (quaiClass) {
        void *iter = NULL;
        const MethodInfo *m = NULL;
        while ((m = p_class_get_methods(quaiClass, &iter)) != NULL) {
            if (strcmp(p_method_get_name(m), "GanSpeed") == 0) {
                void *fn = *(void **)m;
                if (fn) {
                    MSHookFunction(fn, (void *)hook_QuaiSpeed, (void **)&orig_QuaiSpeed);
                    total++;
                }
            }
        }
    }

    g_hooked = total;
    if (total > 0) snprintf(g_err, sizeof(g_err), "OK: %d hook", total);
    else           snprintf(g_err, sizeof(g_err), "Loi tim ham");
}

/* --- Khởi động --- */
static void *ZakaThread(void *arg) {
    (void)arg;
    for (int i = 0; i < 240; i++) {
        if (ResolveApi() && p_domain_get() != NULL) {
            InstallHooks();
            return NULL;
        }
        usleep(500 * 1000);
    }
    snprintf(g_err, sizeof(g_err), "Timeout IL2CPP");
    return NULL;
}

void ZakaCoreStart(void) {
    static int started = 0;
    if (started) return;
    started = 1;
    pthread_t t;
    if (pthread_create(&t, NULL, ZakaThread, NULL) == 0) pthread_detach(t);
}
