# Poyga

Flutter'da yozilgan multiplayer poyga: Android, iOS, macOS, Windows, Linux.
Bitta xonada 8 tagacha mashina (o'yinchilar va botlar). Poyga 3D ko'rinishda
(`flutter_scene`), tepadan 2D ko'rinishga bitta tugma bilan o'tiladi.

## Ishga tushirish

Loyiha Flutter 3.50.4 talab qiladi. Kompyuterda asosiy `flutter` boshqa versiya
bo'lsa, `./flutterw` ishlating: u `~/FlutterSDK/flutter-3-50-4` ni chaqiradi.

```bash
./flutterw run -d macos
```

## Windows uchun .exe

`.exe` faqat Windows'da yig'iladi. Flutter 3.50.4 va Visual Studio 2022
("Desktop development with C++") o'rnatilgan kompyuterda `build_windows.bat` ni
ishga tushiring: natija `build\Poyga-Windows.zip` da bo'ladi. Do'stlarga
faqat `poyga.exe` ni emas, butun zip'ni yuboring.

Windows bo'lmasa, loyihani GitHub'ga joylang: Actions > "Windows build" tayyor
papkani `Poyga-Windows` nomi bilan beradi.

## Do'stlar bilan o'ynash

**Bitta Wi-Fi'da:** bir kishi "Do'stlar uchun o'yin ochish"ni bosadi, qolganlar
"O'yinga qo'shilish" sahifasida o'yinni ko'radi. Ro'yxatda chiqmasa, host
ekranidagi manzilni qo'lda kiriting. Host ilovadan chiqsa, o'yin tugaydi.

**Internet orqali:** serverni ochiq IP'li kompyuter yoki VPS'da ishga tushiring:

```bash
dart run bin/server.dart 4040
```

Keyin "O'yinga qo'shilish" sahifasida manzilni kiriting (`server.uz:4040` yoki
TLS proksi ortida `wss://server.uz`).

## Boshqaruv

| | Klaviatura | Telefon |
|---|---|---|
| Gaz | W / ↑ | avtomatik |
| Tormoz, orqaga | S / ↓ | qizil tugma |
| Burilish | A D / ← → | chapdagi rul |
| Drift | Probel | sariq tugma |
| Nitro | Shift | feruza tugma |
| 3D / tepadan ko'rinish | C | xarita tugmasi |
| Chiqish | Esc | ✕ |

Drift nitroni tezroq to'ldiradi.

## Tuzilishi

- `lib/core` — trassalar, fizika, botlar (sof Dart)
- `lib/net` — server, mijoz, Wi-Fi qidiruvi
- `lib/ui` — ekranlar va 2D chizish
- `lib/ui/scene3d` — 3D dunyo, mashinalar va kamera (modellar kod bilan quriladi)
- `bin/server.dart` — alohida server

Har bir o'yinchi o'z mashinasini o'zi hisoblaydi; server xonalar, aylanalar,
natijalar va botlarni boshqaradi va juda katta sakrashlarni rad etadi. Bu to'liq
firibgarlikdan himoya emas: ommaviy musobaqa uchun fizikani serverga ko'chirish
kerak bo'ladi.

## 3D haqida

3D `flutter_scene` 0.25 orqali barcha platformalarda yoqilgan va Flutter 3.50+
talab qiladi. iPhone va Mac'da to'liq yorug'lik va soyalar, Android, Windows va
Linux'da esa yengilroq rejim ishlaydi (yorug'lik oldindan hisoblanadi).

3D birinchi soniyalarda qotib qolsa, keyingi ochilishda o'yin o'zi 2D'ga o'tadi
(tugma orqali qayta sinash mumkin). 3D umuman ishlamaydigan qurilmada o'yin 2D
ko'rinishda davom etadi.
