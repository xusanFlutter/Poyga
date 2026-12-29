# Poyga

Flutter'da yozilgan multiplayer poyga: Android, iOS, macOS, Windows, Linux.
Bitta xonada 8 tagacha mashina (o'yinchilar va botlar). Poyga 3D ko'rinishda
(`flutter_scene`).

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
| Chiqish | Esc | ✕ |
| Kuch ishlatish | Q va E | yulduzli tugmalar |

Drift nitroni tezroq to'ldiradi.

**Qamchiq dovoni** (3,4 km) trassasida sariq o'qli tramplinlar, tunnel, o'rtasi
siniq ko'prik va devorsiz chekkalar (qizil ustunchalar) bor. Jardan o'tish uchun
taxminan 160 km/soat kerak. Jarga tushgan mashina 2 soniyadan keyin yo'lga
qaytadi.

## Mashinalar

Lobbyda tanlanadi, poyga paytida almashmaydi.

| | Kuchli tomoni | Zaif tomoni |
|---|---|---|
| **Karvon** | muvozanatli | alohida ustunligi yo'q |
| **Lochin** | tezlanish, burilish | yengil, chekkada sekin |
| **Arxar** | yo'l chekkasi, sakrash | asfaltda tezligi pastroq |
| **Qo'rg'on** | eng katta tezlik, og'irlik | sekin tezlanadi |

Ko'rsatkichlar `lib/core/car.dart` dagi `CarKind` da.

## Shikast

Devorga urilish va qirilish, boshqa mashina bilan to'qnashuv va Burgut mashinani
shikastlaydi, kuzov aynan urilgan joyidan pachoqlanadi. Og'ir mashina kamroq
zarar ko'radi, Gumbaz hammasidan saqlaydi.

- 50% dan kam: mashina tutaydi, 25% dan kam: olov chiqadi
- 0%: qo'lda Usta bo'lsa, u o'zi ishlab 60% gacha tiklaydi; bo'lmasa poyga shu
  ishtirokchi uchun tugaydi va u qolganlarni kuzatadi

## Kuchlar

Yo'ldagi koshin yulduzlaridan yig'iladi, bir vaqtda ikkitasi saqlanadi.
Ikkalasi band bo'lsa, eng eskisi (Q) yangi olinganiga almashadi. Host kuchlarni
lobbyda o'chirib qo'yishi mumkin.

- **Burgut** — oldindagi eng yaqin raqibni quvadi; drift uni adashtiradi
- **Gumbaz** — 3 soniya himoya; zarbadan sal oldin ochilsa, burgutni qaytaradi
- **Shamol** — tezlik beradi va sakrashni uzaytiradi
- **Qum bo'roni** — orqadagilarga yo'lni to'sadi va sirpantiradi
- **Arqon** — yaqin raqibni sekinlatadi, sizni oldinga tortadi
- **Usta** — mashinani tuzatadi, bir lahza sekinlatadi

Qoidalar `lib/core/arena.dart` da, ularni server hisoblaydi.

## Tuzilishi

- `lib/core` — trassalar, fizika, botlar (sof Dart)
- `lib/net` — server, mijoz, Wi-Fi qidiruvi
- `lib/ui` — ekranlar va belgilar
- `lib/ui/scene3d` — 3D dunyo, mashinalar va kamera (modellar kod bilan quriladi)
- `bin/server.dart` — alohida server

Har bir o'yinchi o'z mashinasini o'zi hisoblaydi; server xonalar, aylanalar,
natijalar va botlarni boshqaradi va juda katta sakrashlarni rad etadi. Bu to'liq
firibgarlikdan himoya emas: ommaviy musobaqa uchun fizikani serverga ko'chirish
kerak bo'ladi.

## Grafika

Poyga ichidagi sozlama tugmasi orqali tanlanadi va saqlanadi:

| Daraja | Nima bor | Standart |
|---|---|---|
| Yengil | oldindan hisoblangan yorug'lik, effektlarsiz | |
| O'rta | haqiqiy soya, teksturalar, tutun, bloom | Android |
| Yuqori | + atrof soyasi, ko'cha va tunnel chiroqlari, quyuq o'simliklar | iPhone, Windows, Linux |
| Maksimal | + akslanish, linza shu'lasi, 1024 px teksturalar | Mac |

Shu menyuda **aqlli kattalashtirish** ham bor: sahna kamroq pikselda chizilib,
`shaders/tiniq.frag` bilan tiklanadi. "Sifat" (85%, standart) deyarli
sezilmaydi, "Tezlik" (67%) tezroq, lekin mayda detal yumshoqroq.

Teksturalar ham, modellar ham kod bilan yaratiladi (`textures.dart`,
`world_mesh.dart`). Kadr tezligi tushsa, dvigatel piksellar sonini o'zi
kamaytiradi. Android, Windows va Linux'da 3D qotib qolgan bo'lsa, keyingi
ochilishda daraja bir pog'ona pasayadi. 3D umuman ishlamaydigan qurilmada
o'yin ishlamaydi.
