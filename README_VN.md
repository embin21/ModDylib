# ZakaMOV — Tweak cho **Mercs of Vanta 4.054** (`com.ssgamer.mercsofvanta`)

## 0. Điều đầu tiên: file IPA bạn đưa KHÔNG phải RenderWare/GTA

Mình đã mở `Mercs_of_Vanta_v1.6.34_Decrypted.ipa` (thực tế bên trong là **v4.054**) và kiểm từng thứ:

| Bạn giả định | Thực tế trong file |
|---|---|
| C++ RenderWare engine | **Unity IL2CPP** (`Frameworks/UnityFramework.framework`, `Data/Managed/Metadata/global-metadata.dat`) |
| `CPed::GetHealth` | **không tồn tại** (quét metadata: `CPed` = 0 hit, `CWeapon` = 0, `CWorld` = 0, `RenderWare` = 0) |
| `CWeapon::FireInstantHit` | **không tồn tại** — game không phải FPS, không có hitscan |
| `CWorld::ProcessLineOfSight` | **không tồn tại** — không có wallhack để làm |
| Anti-debug cần bypass | **không có** anti-debug / anti-cheat / jailbreak check ở tầng C# |

Nên toàn bộ phần hook bên dưới là **IL2CPP thật**, lấy tên class/method từ chính
`global-metadata.dat` của bản này (metadata **không mã hoá**, magic `AF 1B B1 FA`, version 31):

- 15.573 type, 121.534 method, 75.140 field đã dump được.
- Binary `UnityFramework` đã giải mã (`cryptid = 0`), arm64, `__TEXT` 90 MB.

## 1. Hàm thật dùng để mod (đã đối chiếu metadata)

| Class | Method | Chữ ký thật | Dùng cho |
|---|---|---|---|
| `QuaiGameplay` | `NhanSatThuong` (3 overload) | `void (float satThuong, …)` | quái nhận damage → **damage hack / one-hit** |
| `HeroChiSoGameplay` | `NhanSatThuong` | `void (float satThuong)` | hero nhận damage → **god mode** |
| `LinhDanhThueChiSoGameplay` | `NhanSatThuong` | `void (float satThuong, bool cuaChu)` | lính đánh thuê → **god mode** |
| `LinhDauTruongOnlineGameplay` | `NhanSatThuong` | `void (float satThuong, …)` | PvP online → **god mode** |
| `QuaiGameplay` | `GaySatThuong` | `void (target, …)` | quái gây damage |
| `QuaiGameplay` | `TieuDietNgay` (2 overload) | `void (…, nguon)` | giết ngay (hàm có sẵn của game) |
| `#` | `TinhSatThuongDonDanh` (20 class `BoNao*`) | `float (chiSo, target)` | tính damage đánh gần |

Xác nhận kiểu tham số bằng type-index trong metadata: `NhanSatThuong` param0 có type index
**30515**, trùng đúng type index của `set_HienTaiHP(float value)` → **float**. Đây là lý do
hook nhân `float` là đúng, không phải đoán.

## 2. Vì sao bản này KHÔNG hardcode offset (và khi nào thì dùng)

`_dyld_get_image_header(0)` trong đề bài của bạn **sai với app này**:
image 0 là executable `MercsofVanta` (88 KB, chỉ là wrapper), còn toàn bộ code C# nằm trong
`Frameworks/UnityFramework.framework/UnityFramework`. Cộng thêm: binary dùng
**chained fixups** nên bảng `methodPointers` bị mã hoá con trỏ, không đọc tĩnh được.

Nên tweak resolve **theo tên** đúng lúc runtime:

```
il2cpp_domain_get → il2cpp_domain_get_assemblies → il2cpp_assembly_get_image
→ il2cpp_class_from_name(image, "", "QuaiGameplay")
→ il2cpp_class_get_methods → so tên + param count
→ *(void**)methodInfo  =  methodPointer   →  MSHookFunction
```

Ưu điểm: không lệ thuộc offset, game update vẫn chạy; không crash vì offset lệch.

Nếu bạn vẫn muốn offset cứng (để import vào menu có sẵn): mở `Tweak.xm`, đặt
`#define ZAKA_USE_RVA 1`, rồi lấy **RVA** từ `Il2CppDumper` → `dump.cs`
(dòng `// RVA: 0x1A2B3C4 Offset: 0x1A2B3C4`), điền vào chỗ `0x123456`.
`ZakaRva(rva)` đã tự cộng base của **UnityFramework**, bạn không cần tự tính.

> RVA của Il2CppDumper = VA − image base, nên dùng trực tiếp với `ZakaRva()` là khớp.

## 3. Ba tính năng (và một cái không tồn tại)

| Biến | Mặc định | Tác dụng |
|---|---|---|
| `g_GodMode` | `false` | damage vào hero/lính/PvP bị ép = 0 |
| `g_DamageHack` | `false` | damage vào quái × `g_DamageMul` |
| `g_DamageMul` | `10.0f` | hệ số (menu bấm đổi: 2/5/10/25/50/100/500) |
| `g_InstantKill` | `false` | damage vào quái = 1e9 → chết ngay |
| `g_BypassAntiDebug` | `true` | chặn `ptrace(PT_DENY_ATTACH)` (dự phòng, game không dùng) |

**Wallhack: không làm được, và cũng không cần** — game auto-battler, không có
`ProcessLineOfSight`/raycast đạn. Không có "tường" để bắn xuyên. Mình thay bằng
`g_InstantKill` (kết quả tương đương về mặt "xoá mục tiêu ngay").

## 4. Build

```bash
# Theos, máy Mac hoặc Linux đều được
export THEOS=~/theos
cd ZakaMOV
make package                     # rootful
make package THEOS_PACKAGE_SCHEME=rootless   # cho Dopamine
```

Ra `packages/com.zaka.mercsofvanta_1.0.0_iphoneos-arm64.deb`.

### Cài bằng eSign (không jailbreak)
1. Build trên Mac/CI → lấy `ZakaMOV.dylib` trong `.theos/obj/` (hoặc trong `.deb`, giải nén
   `Library/MobileSubstrate/DynamicLibraries/ZakaMOV.dylib`).
2. eSign → Import IPA → Signature → **bật "Sign dylibs/Frameworks"** →
   Add dylib → chọn `ZakaMOV.dylib` → Sign → Install.
3. Vào game, đợi ~3 giây, nút tròn **E** hiện góc phải (kéo được).

### Có jailbreak (Dopamine, rootless)
Cài `.deb` rootless bằng Sileo, respring. Tweak tự load.

## 5. Nối vào menu ImGui/UIKit của bạn

Chỉ cần `#include "ZakaMenuVars.h"` rồi đọc/ghi 5 biến `g_*`.
Menu có sẵn trong tweak tắt bằng `#define ZAKA_BUILTIN_MENU 0`.
Biến là `extern bool`, không cần gọi hàm, đổi giá trị là hook ăn ngay frame sau.

## 6. Debug nếu không thấy tác dụng

Log: `Documents/ZakaMenu/zaka.log` (lấy bằng 3uTools/iMazing/Filza).

```
[v1] loaded. base UnityFramework = 0x1xxxxxxx     ← resolve được image
[ui] da gan menu vao window                        ← menu đã gắn
hooks: 6 | OK: 6 hook                              ← xem trong panel, dòng trạng thái
```

- `hooks: 0 | khong tim thay class/method` → metadata/version khác bản mình dump,
  gửi mình file log + đúng bản IPA.
- `hooks: 0 | timeout: il2cpp chua san sang` → máy quá chậm hoặc app chưa vào scene.

## 7. Giới hạn — nói thẳng

1. **Chưa test trên máy thật**: mình không có thiết bị iOS. Đã kiểm: metadata parse đúng,
   tên hàm đúng, kiểu tham số float đúng, code C compile sạch (`zig cc`, arm64).
   Phần chưa kiểm là hành vi runtime trên iOS 26.
2. **Damage/HP có thể là server-side**: nếu trận đấu do server mô phỏng và client chỉ phát
   lại, god mode/damage hack sẽ chỉ ăn ở client (hiển thị) và server sẽ ghi đè.
   Muốn biết chắc phải log traffic — nói mình, mình làm sniffer.
3. **Kết quả trận gửi lên server**: dùng `g_InstantKill` với acc chính có nguy cơ bị đánh dấu.
   Test acc phụ trước.
4. Class `QuaiGameplay` có 113 field (có `hienTaiHP`, `MauNhanSatThuong`, `daBaoChet`) —
   nếu bạn muốn kiểu "HP luôn đầy" thì hook `set_HienTaiHP` cũng làm được, nói mình thêm.

— Cre : Telegram @ipkill_21
