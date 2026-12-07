#include "ZakaCore.h"
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <pthread.h>
#include <unistd.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>

// Keep the menu-facing state symbols stable.
bool  g_GodMode = false;
bool  g_DamageHack = false;
bool  g_InstantKill = false;
bool  g_SpeedHack = false;
bool  g_AttackSpeedHack = false;
bool  g_BypassAntiDebug = true;
float g_DamageMul = 10.0f;

static volatile int g_hooked = 0;
static char g_err[256] = "Core chua khoi tao";

const char *ZakaLastError(void) { return g_err; }
int ZakaHookCount(void) { return g_hooked; }

// IL2CPP declarations. Resolve all symbols before making any call through them.
typedef struct Il2CppDomain Il2CppDomain;
typedef struct Il2CppAssembly Il2CppAssembly;
typedef struct Il2CppImage Il2CppImage;
typedef struct Il2CppClass Il2CppClass;
typedef struct MethodInfo MethodInfo;

static Il2CppDomain *(*p_domain_get)(void) = NULL;
static const Il2CppAssembly **(*p_domain_get_assemblies)(const Il2CppDomain *, size_t *) = NULL;
static const Il2CppImage *(*p_assembly_get_image)(const Il2CppAssembly *) = NULL;
static Il2CppClass *(*p_class_from_name)(const Il2CppImage *, const char *, const char *) = NULL;
static const MethodInfo *(*p_class_get_methods)(Il2CppClass *, void **) = NULL;
static const char *(*p_method_get_name)(const MethodInfo *) = NULL;
static unsigned int (*p_method_get_param_count)(const MethodInfo *) = NULL;

static int UnityFrameworkIsLoaded(void) {
    const uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; ++i) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "/UnityFramework.framework/UnityFramework"))
            return 1;
    }
    return 0;
}

unsigned long ZakaUnityBase(void) {
    const uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; ++i) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "/UnityFramework.framework/UnityFramework"))
            return (unsigned long)(uintptr_t)_dyld_get_image_header(i);
    }
    return 0;
}

void *ZakaRva(unsigned int rva) {
    const unsigned long base = ZakaUnityBase();
    return base ? (void *)(uintptr_t)(base + rva) : NULL;
}

static int ResolveApi(void) {
    // Clear first so a partial resolution can never leave stale pointers.
    p_domain_get = NULL;
    p_domain_get_assemblies = NULL;
    p_assembly_get_image = NULL;
    p_class_from_name = NULL;
    p_class_get_methods = NULL;
    p_method_get_name = NULL;
    p_method_get_param_count = NULL;

    if (!UnityFrameworkIsLoaded()) {
        snprintf(g_err, sizeof(g_err), "Dang cho UnityFramework");
        return 0;
    }

    p_domain_get = (Il2CppDomain *(*)(void))dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
    p_domain_get_assemblies = (const Il2CppAssembly **(*)(const Il2CppDomain *, size_t *))dlsym(RTLD_DEFAULT, "il2cpp_domain_get_assemblies");
    p_assembly_get_image = (const Il2CppImage *(*)(const Il2CppAssembly *))dlsym(RTLD_DEFAULT, "il2cpp_assembly_get_image");
    p_class_from_name = (Il2CppClass *(*)(const Il2CppImage *, const char *, const char *))dlsym(RTLD_DEFAULT, "il2cpp_class_from_name");
    p_class_get_methods = (const MethodInfo *(*)(Il2CppClass *, void **))dlsym(RTLD_DEFAULT, "il2cpp_class_get_methods");
    p_method_get_name = (const char *(*)(const MethodInfo *))dlsym(RTLD_DEFAULT, "il2cpp_method_get_name");
    p_method_get_param_count = (unsigned int (*)(const MethodInfo *))dlsym(RTLD_DEFAULT, "il2cpp_method_get_param_count");

    if (!p_domain_get || !p_domain_get_assemblies || !p_assembly_get_image ||
        !p_class_from_name || !p_class_get_methods ||
        !p_method_get_name || !p_method_get_param_count) {
        snprintf(g_err, sizeof(g_err), "IL2CPP API chua day du");
        return 0;
    }

    return 1;
}

static void *ZakaThread(void *arg) {
    (void)arg;

    // Unity can load its framework before IL2CPP has initialized its domain.
    // Poll readiness; never enumerate classes or install unverified hooks here.
    for (int attempt = 0; attempt < 240; ++attempt) {
        if (ResolveApi()) {
            Il2CppDomain *domain = p_domain_get ? p_domain_get() : NULL;
            if (domain) {
                snprintf(g_err, sizeof(g_err), "IL2CPP san sang; hooks dang tat de kiem tra crash");
                return NULL;
            }
            snprintf(g_err, sizeof(g_err), "Unity da nap; dang cho IL2CPP domain");
        }
        usleep(500 * 1000);
    }

    if (!UnityFrameworkIsLoaded())
        snprintf(g_err, sizeof(g_err), "Timeout: UnityFramework khong duoc nap");
    else
        snprintf(g_err, sizeof(g_err), "Timeout: IL2CPP chua san sang");
    return NULL;
}

void ZakaCoreStart(void) {
    static int started = 0;
    if (__atomic_exchange_n(&started, 1, __ATOMIC_ACQ_REL))
        return;

    pthread_t thread;
    const int result = pthread_create(&thread, NULL, ZakaThread, NULL);
    if (result == 0) {
        pthread_detach(thread);
        snprintf(g_err, sizeof(g_err), "Core thread da khoi dong");
    } else {
        snprintf(g_err, sizeof(g_err), "Khong tao duoc core thread: %d", result);
    }
}
