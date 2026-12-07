//
//  ZakaCore.h — Mercs of Vanta (com.ssgamer.mercsofvanta) mod core
//  Target: Unity IL2CPP, arm64, iOS 15+
//
#ifndef ZAKA_CORE_H
#define ZAKA_CORE_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---- Biến điều khiển. Menu của bạn chỉ cần set mấy cái này ---- */
extern bool  g_GodMode;        /* true  = hero/linh không mất máu          */
extern bool  g_DamageHack;     /* true  = damage vào quái nhân g_DamageMul  */
extern bool  g_InstantKill;    /* true  = đánh quái là chết ngay            */
extern bool  g_BypassAntiDebug;/* true  = chặn ptrace(PT_DENY_ATTACH)       */
extern float g_DamageMul;      /* mặc định 10.0f                            */

/* ---- API nội bộ ---- */
void  ZakaCoreStart(void);     /* gọi 1 lần trong %ctor (an toàn: tự retry) */
int   ZakaHookCount(void);     /* số hook đã cài, để log/menu hiển thị      */
const char *ZakaLastError(void);

/* Base của UnityFramework (KHÔNG phải image 0 — image 0 là MercsofVanta) */
unsigned long ZakaUnityBase(void);
void  *ZakaRva(unsigned int rva);   /* base + rva, cho chế độ offset cứng  */

#ifdef __cplusplus
}
#endif
#endif
