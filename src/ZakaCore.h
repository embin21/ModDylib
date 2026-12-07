#ifndef ZAKA_CORE_H
#define ZAKA_CORE_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

extern bool  g_GodMode;
extern bool  g_DamageHack;
extern bool  g_InstantKill;
extern bool  g_MoveSpeedHack;
extern bool  g_AttackSpeedHack;

extern float g_DamageMul;
extern float g_MoveSpeedMul;
extern float g_AttackSpeedMul;

void ZakaCoreStart(void);
int ZakaHookCount(void);
const char *ZakaLastError(void);
unsigned long ZakaUnityBase(void);
void *ZakaRva(unsigned int rva);

#ifdef __cplusplus
}
#endif
#endif
