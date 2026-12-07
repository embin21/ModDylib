//
//  ZakaCore.h — Mercs of Vanta (com.ssgamer.mercsofvanta) mod core
//  Target: Unity IL2CPP, arm64, iOS 15+
//
#ifndef ZakaCore_h
#define ZakaCore_h

#include <stdbool.h>

// Khai báo extern cho tất cả các biến toàn cục
extern bool g_GodMode;
extern bool g_DamageHack;
extern bool g_InstantKill;
extern bool g_SpeedHack;
extern bool g_AttackSpeedHack;
extern bool g_BypassAntiDebug;
extern float g_DamageMul;

// Khai báo extern cho các hàm
extern const char *ZakaLastError(void);
extern int ZakaHookCount(void);
extern unsigned long ZakaUnityBase(void);
extern void *ZakaRva(unsigned int rva);
extern void ZakaCoreStart(void);

#endif
