//
//  ZakaCore.h — Mercs of Vanta (com.ssgamer.mercsofvanta) mod core
//  Target: Unity IL2CPP, arm64, iOS #ifndef ZakaCore_h
#ifndef ZakaCore_h
#define ZakaCore_h

#include <stdbool.h>

extern bool g_GodMode;
extern bool g_DamageHack;
extern bool g_InstantKill;
extern bool g_SpeedHack;
extern bool g_AttackSpeedHack;
extern bool g_BypassAntiDebug;
extern float g_DamageMul;

extern const char *ZakaLastError(void);
extern int ZakaHookCount(void);
extern unsigned long ZakaUnityBase(void);
extern void *ZakaRva(unsigned int rva);
extern void ZakaCoreStart(void);

#endif
