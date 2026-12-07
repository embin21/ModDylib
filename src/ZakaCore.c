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

extern void MSHookFunction(void *symbol, void *replace, void **result);

bool  g_GodMode = false;
bool  g_DamageHack = false;
bool  g_InstantKill = false;
bool  g_MoveSpeedHack = false;
bool  g_AttackSpeedHack = false;
float g_DamageMul = 10.0f;
float g_MoveSpeedMul = 2.0f;
float g_AttackSpeedMul = 2.0f;

static volatile int g_hooked = 0;
static char g_err[256] = "chua khoi dong";
const char *ZakaLastError(void) { return g_err; }
int ZakaHookCount(void) { return g_hooked; }

typedef struct Il2CppDomain Il2CppDomain;
typedef struct Il2CppAssembly Il2CppAssembly;
typedef struct Il2CppImage Il2CppImage;
typedef struct Il2CppClass Il2CppClass;
typedef struct Il2CppType Il2CppType;
typedef struct MethodInfo MethodInfo;

static Il2CppDomain *(*p_domain_get)(void);
static const Il2CppAssembly **(*p_domain_get_assemblies)(const Il2CppDomain *, size_t *);
static const Il2CppImage *(*p_assembly_get_image)(const Il2CppAssembly *);
static Il2CppClass *(*p_class_from_name)(const Il2CppImage *, const char *, const char *);
static const MethodInfo *(*p_class_get_methods)(Il2CppClass *, void **);
static const char *(*p_method_get_name)(const MethodInfo *);
static unsigned int (*p_method_get_param_count)(const MethodInfo *);
static const Il2CppType *(*p_method_get_param)(const MethodInfo *, unsigned int);
static const Il2CppType *(*p_method_get_return_type)(const MethodInfo *);
static char *(*p_type_get_name)(const Il2CppType *);
static void (*p_free)(void *);

static int ResolveApi(void) {
    p_domain_get = (Il2CppDomain *(*)(void))dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
    p_domain_get_assemblies = (const Il2CppAssembly **(*)(const Il2CppDomain *, size_t *))dlsym(RTLD_DEFAULT, "il2cpp_domain_get_assemblies");
    p_assembly_get_image = (const Il2CppImage *(*)(const Il2CppAssembly *))dlsym(RTLD_DEFAULT, "il2cpp_assembly_get_image");
    p_class_from_name = (Il2CppClass *(*)(const Il2CppImage *, const char *, const char *))dlsym(RTLD_DEFAULT, "il2cpp_class_from_name");
    p_class_get_methods = (const MethodInfo *(*)(Il2CppClass *, void **))dlsym(RTLD_DEFAULT, "il2cpp_class_get_methods");
    p_method_get_name = (const char *(*)(const MethodInfo *))dlsym(RTLD_DEFAULT, "il2cpp_method_get_name");
    p_method_get_param_count = (unsigned int (*)(const MethodInfo *))dlsym(RTLD_DEFAULT, "il2cpp_method_get_param_count");
    p_method_get_param = (const Il2CppType *(*)(const MethodInfo *, unsigned int))dlsym(RTLD_DEFAULT, "il2cpp_method_get_param");
    p_method_get_return_type = (const Il2CppType *(*)(const MethodInfo *))dlsym(RTLD_DEFAULT, "il2cpp_method_get_return_type");
    p_type_get_name = (char *(*)(const Il2CppType *))dlsym(RTLD_DEFAULT, "il2cpp_type_get_name");
    p_free = (void (*)(void *))dlsym(RTLD_DEFAULT, "il2cpp_free");
    return p_domain_get && p_domain_get_assemblies && p_assembly_get_image &&
           p_class_from_name && p_class_get_methods && p_method_get_name &&
           p_method_get_param_count && p_method_get_param &&
           p_method_get_return_type && p_type_get_name;
}

unsigned long ZakaUnityBase(void) {
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "UnityFramework"))
            return (unsigned long)(uintptr_t)_dyld_get_image_header(i);
    }
    return 0;
}
void *ZakaRva(unsigned int rva) {
    unsigned long base = ZakaUnityBase();
    return base ? (void *)(uintptr_t)(base + rva) : NULL;
}

static Il2CppClass *FindClass(Il2CppDomain *domain, const char *name) {
    size_t count = 0;
    const Il2CppAssembly **assemblies = p_domain_get_assemblies(domain, &count);
    if (!assemblies) return NULL;
    for (size_t i = 0; i < count; i++) {
        const Il2CppImage *image = p_assembly_get_image(assemblies[i]);
        if (!image) continue;
        Il2CppClass *klass = p_class_from_name(image, "", name);
        if (klass) return klass;
    }
    return NULL;
}

static int TypeIs(const Il2CppType *type, const char *expected) {
    if (!type || !p_type_get_name) return 0;
    char *name = p_type_get_name(type);
    if (!name) return 0;
    int equal = strcmp(name, expected) == 0;
    if (p_free) p_free(name);
    return equal;
}

static int SignatureIs(const MethodInfo *method, const char *ret,
                       unsigned int count, const char **params) {
    if (p_method_get_param_count(method) != count) return 0;
    if (!TypeIs(p_method_get_return_type(method), ret)) return 0;
    for (unsigned int i = 0; i < count; i++)
        if (!TypeIs(p_method_get_param(method, i), params[i])) return 0;
    return 1;
}

/* IL2CPP MethodInfo begins with methodPointer on the target Unity ABI.
   Keep the extraction isolated so it can be changed if the runtime layout differs. */
static void *MethodPointer(const MethodInfo *method) {
    void *pointer = NULL;
    if (method) memcpy(&pointer, method, sizeof(pointer));
    return pointer;
}

typedef void (*Damage1)(void *, float, const MethodInfo *);
typedef void (*Damage2)(void *, float, bool, const MethodInfo *);
typedef void (*Damage3)(void *, float, bool, void *, const MethodInfo *);
typedef void (*FloatSetter)(void *, float, const MethodInfo *);
typedef float (*FloatGetter)(void *, const MethodInfo *);

static Damage1 orig_quai_dmg1, orig_hero_dmg, orig_merc_dmg, orig_arena_dmg;
static Damage2 orig_quai_dmg2;
static Damage3 orig_quai_dmg3;
static FloatSetter orig_hero_speed, orig_merc_speed, orig_arena_speed;
static FloatSetter orig_hero_attack, orig_merc_attack;
static FloatGetter orig_arena_attack;

static float ApplyDamage(float damage) {
    if (g_InstantKill) return 1000000000.0f;
    return g_DamageHack ? damage * g_DamageMul : damage;
}
static float ApplySpeed(float speed) {
    return g_MoveSpeedHack ? speed * g_MoveSpeedMul : speed;
}
static float ApplyAttackSpeed(float speed) {
    return g_AttackSpeedHack ? speed * g_AttackSpeedMul : speed;
}

static void hk_quai_dmg1(void *self, float d, const MethodInfo *mi) {
    if (orig_quai_dmg1) orig_quai_dmg1(self, ApplyDamage(d), mi);
}
static void hk_quai_dmg2(void *self, float d, bool crit, const MethodInfo *mi) {
    if (orig_quai_dmg2) orig_quai_dmg2(self, ApplyDamage(d), crit, mi);
}
static void hk_quai_dmg3(void *self, float d, bool crit, void *source, const MethodInfo *mi) {
    if (orig_quai_dmg3) orig_quai_dmg3(self, ApplyDamage(d), crit, source, mi);
}
static void hk_hero_dmg(void *self, float d, const MethodInfo *mi) {
    if (orig_hero_dmg) orig_hero_dmg(self, g_GodMode ? 0.0f : d, mi);
}
static void hk_merc_dmg(void *self, float d, const MethodInfo *mi) {
    if (orig_merc_dmg) orig_merc_dmg(self, g_GodMode ? 0.0f : d, mi);
}
static void hk_arena_dmg(void *self, float d, const MethodInfo *mi) {
    if (orig_arena_dmg) orig_arena_dmg(self, g_GodMode ? 0.0f : d, mi);
}
static void hk_hero_speed(void *self, float v, const MethodInfo *mi) {
    if (orig_hero_speed) orig_hero_speed(self, ApplySpeed(v), mi);
}
static void hk_merc_speed(void *self, float v, const MethodInfo *mi) {
    if (orig_merc_speed) orig_merc_speed(self, ApplySpeed(v), mi);
}
static void hk_arena_speed(void *self, float v, const MethodInfo *mi) {
    if (orig_arena_speed) orig_arena_speed(self, ApplySpeed(v), mi);
}
static void hk_hero_attack(void *self, float v, const MethodInfo *mi) {
    if (orig_hero_attack) orig_hero_attack(self, ApplyAttackSpeed(v), mi);
}
static void hk_merc_attack(void *self, float v, const MethodInfo *mi) {
    if (orig_merc_attack) orig_merc_attack(self, ApplyAttackSpeed(v), mi);
}
static float hk_arena_attack(void *self, const MethodInfo *mi) {
    float v = orig_arena_attack ? orig_arena_attack(self, mi) : 1.0f;
    return ApplyAttackSpeed(v);
}

static int InstallOne(Il2CppClass *klass, const char *method_name,
                      const char *ret, unsigned int argc, const char **argv,
                      void *replacement, void **original) {
    if (!klass) return 0;
    void *iter = NULL;
    const MethodInfo *method = NULL;
    while ((method = p_class_get_methods(klass, &iter)) != NULL) {
        const char *name = p_method_get_name(method);
        if (!name || strcmp(name, method_name) != 0) continue;
        if (!SignatureIs(method, ret, argc, argv)) continue;
        void *target = MethodPointer(method);
        if (!target || !replacement || !original || *original) return 0;
        MSHookFunction(target, replacement, original);
        if (*original) {
            __sync_add_and_fetch(&g_hooked, 1);
            return 1;
        }
        return 0;
    }
    return 0;
}

static void InstallHooks(void) {
    static const char *f1[] = { "System.Single" };
    static const char *f2[] = { "System.Single", "System.Boolean" };
    static const char *f3[] = { "System.Single", "System.Boolean", "UnityEngine.Object" };
    Il2CppDomain *domain = p_domain_get();
    if (!domain) { snprintf(g_err, sizeof(g_err), "domain null"); return; }

    Il2CppClass *quai = FindClass(domain, "QuaiGameplay");
    Il2CppClass *hero = FindClass(domain, "HeroChiSoGameplay");
    Il2CppClass *merc = FindClass(domain, "LinhDanhThueChiSoGameplay");
    Il2CppClass *arena = FindClass(domain, "LinhDauTruongOnlineGameplay");

    int damage = 0, speed = 0, attack = 0;
    damage += InstallOne(quai, "NhanSatThuong", "System.Void", 1, f1, (void *)hk_quai_dmg1, (void **)&orig_quai_dmg1);
    damage += InstallOne(quai, "NhanSatThuong", "System.Void", 2, f2, (void *)hk_quai_dmg2, (void **)&orig_quai_dmg2);
    damage += InstallOne(quai, "NhanSatThuong", "System.Void", 3, f3, (void *)hk_quai_dmg3, (void **)&orig_quai_dmg3);
    damage += InstallOne(hero, "NhanSatThuong", "System.Void", 1, f1, (void *)hk_hero_dmg, (void **)&orig_hero_dmg);
    damage += InstallOne(merc, "NhanSatThuong", "System.Void", 1, f1, (void *)hk_merc_dmg, (void **)&orig_merc_dmg);
    damage += InstallOne(arena, "NhanSatThuong", "System.Void", 1, f1, (void *)hk_arena_dmg, (void **)&orig_arena_dmg);

    speed += InstallOne(hero, "GanSpeed", "System.Void", 1, f1, (void *)hk_hero_speed, (void **)&orig_hero_speed);
    speed += InstallOne(merc, "GanSpeed", "System.Void", 1, f1, (void *)hk_merc_speed, (void **)&orig_merc_speed);
    speed += InstallOne(arena, "GanSpeed", "System.Void", 1, f1, (void *)hk_arena_speed, (void **)&orig_arena_speed);

    attack += InstallOne(hero, "DatHeSoTocDoAnimationTanCong", "System.Void", 1, f1, (void *)hk_hero_attack, (void **)&orig_hero_attack);
    attack += InstallOne(merc, "DatHeSoTocDoAnimation", "System.Void", 1, f1, (void *)hk_merc_attack, (void **)&orig_merc_attack);
    attack += InstallOne(arena, "LayHeSoTocDoAnimationTanCong", "System.Single", 0, NULL, (void *)hk_arena_attack, (void **)&orig_arena_attack);

    if (g_hooked > 0)
        snprintf(g_err, sizeof(g_err), "OK: damage=%d speed=%d attack=%d", damage, speed, attack);
    else
        snprintf(g_err, sizeof(g_err), "khong hook duoc method: kiem tra IL2CPP ABI/API");
}

static void *ZakaThread(void *arg) {
    (void)arg;
    for (int i = 0; i < 240; i++) {
        if (ResolveApi()) {
            Il2CppDomain *domain = p_domain_get();
            if (domain && FindClass(domain, "QuaiGameplay")) {
                InstallHooks();
                return NULL;
            }
        }
        usleep(500000);
    }
    snprintf(g_err, sizeof(g_err), "timeout: IL2CPP chua san sang");
    return NULL;
}

void ZakaCoreStart(void) {
    static int started = 0;
    if (__sync_lock_test_and_set(&started, 1)) return;
    pthread_t thread;
    if (pthread_create(&thread, NULL, ZakaThread, NULL) == 0)
        pthread_detach(thread);
    else
        snprintf(g_err, sizeof(g_err), "pthread_create failed");
}
