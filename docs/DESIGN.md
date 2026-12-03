# Design System: Remote TV — Liquid Glass

Bahasa visual aplikasi Remote TV (Android, Linux, macOS) memakai gaya **Liquid Glass**: kontrol berupa lensa kaca tebal yang **membiaskan** (bukan sekadar mem-blur) konten di belakangnya, dengan dua garis tepi terang yang mengikuti arah cahaya dan efek "cair" saat ditekan.

Referensi utama: [QWEA0/Liquid-Glass-Android](https://github.com/QWEA0/Liquid-Glass-Android) (Liquid Glass 2.0, replika iOS 26 untuk Android View/AGSL). Dokumen ini **menerjemahkan model optik, parameter material, dan perilaku komponen** dari repo tersebut ke Flutter.

---

## 1. Visual Theme & Atmosphere

> Ruang gelap, seperti duduk di depan TV dengan lampu diredupkan. Konten TV adalah cahaya utama; kontrol mengapung di atasnya sebagai lensa kaca tebal yang menangkap dan membelokkan cahaya itu, bukan menutupinya.

| Dial | Nilai | Artinya |
|---|---|---|
| Density | **4 — Daily App Balanced** | Remote harus bisa dipakai tanpa melihat; tombol besar dengan jarak lega |
| Variance | **3 — Predictable** | Remote adalah alat. Posisi tombol tetap dan simetris agar mudah diingat otot |
| Motion | **6 — Fluid** | Pegas yang berbobot, droplet yang cair, tanpa animasi sinematik yang menghambat |

Prinsip:
1. **Konten sebagai backdrop.** Layar mirror TV, atau backdrop ambient yang diturunkan darinya, selalu ada di belakang kaca. Kaca tanpa detail di belakangnya terlihat datar. Referensi menegaskan: *"refraction is invisible over a flat colour or a smooth gradient."*
2. **Kaca untuk kontrol, bukan untuk konten.** Kaca hanya dipakai untuk elemen yang mengapung: tombol, D-pad, bar, sheet, toast. Daftar dan teks panjang duduk di lapisan solid atau di dalam satu panel kaca.
3. **Kaca tidak membiaskan kaca.** Hanya satu lapis sampling. Tidak ada kaca di atas kaca (mengikuti aturan `BackdropCapture` referensi).
4. **Gelap lebih dulu.** Tema default gelap. Tema terang tersedia, tapi kaca memang paling hidup di atas konten gelap yang kaya warna.

---

## 2. Anatomi Kaca (Model Optik)

Diambil dari pipeline lens referensi (`GlassLensRenderer`, AGSL single pass), lalu di-port ke fragment shader Flutter:

```mermaid
flowchart LR
    A["Backdrop capture<br/>(dengan margin)"] --> B["Gaussian blur<br/>(radius × material)"]
    B --> C["SDF rounded rect<br/>+ anti-alias ±0.75px"]
    C --> D["Normal dari gradien SDF"]
    D --> E["Profil ketebalan<br/>bevel band"]
    E --> F["Refraksi ke dalam<br/>sepanjang normal"]
    F --> G["Dispersi RGB<br/>di tepi"]
    G --> H["Press bulge<br/>di bawah jari"]
    H --> I["Vibrancy saturation<br/>+ adaptive tint / dim"]
    I --> J["Rim highlight<br/>dua lobus simetris"]
```

| Lapisan | Perilaku | Nilai default |
|---|---|---|
| **Blur** | Gaussian; radius = `(overLight ? 12 : 4) + blurAmount × 32` px, dikali `blurScale` material | `blurAmount 0.0625` |
| **Saturation (vibrancy)** | Kurva non-linear: warna pucat dinaikkan banyak, warna jenuh sedikit, highlight dilindungi | `140%` |
| **Bevel** | Pita miring selebar `bevelWidth` di tepi; bagian tengah datar | `48px` (dijepit ke `0.3 × sisi pendek` untuk kontrol kecil) |
| **Refraksi** | Sampel ke arah dalam sepanjang normal × slope, menghasilkan cincin cermin terkompresi di tepi | `refractionHeight 160px` (dijepit `0.7 × sisi pendek`), `falloff 2` (inverse-power) |
| **Dispersi** | Kanal R/G/B dibiaskan `×(1 ∓ dispersion·slope)`, menghasilkan pinggiran spektrum tipis | `0.10` |
| **Rim highlight** | Dua lobus simetris `pow(dot(N,−L), 4.5)` pada sumbu 30° / 210°; garis 2px + glow ≤ 6px di sisi yang menghadap cahaya | Cahaya tetap dari kiri-atas, ±30° dari horizontal |
| **Adaptive tint** | Mengukur luminans backdrop; histeresis 0.60 / 0.45 membalik konten jadi gelap/terang | Sampel 24×24, EMA α 0.35, tiap 350 ms (1000 ms saat hemat baterai) |
| **Press liquid** | `press` 0→1 dalam 180 ms: refraksi +60%, highlight menyempit 35%, tonjolan Gaussian di bawah jari; lepas 320 ms | `pressScale 0.95`, `elasticity 0.15` |

### 2.1 Material

| Token | Diturunkan dari | Blur scale | Dim | Adaptive tint | Base tint | Spec boost | Dipakai untuk |
|---|---|---|---|---|---|---|---|
| `GlassMaterial.regular` | `REGULAR` | 1.0 | 0 | ya | `#FFFFFF` @ 14% (`0x24FFFFFF`) | 1.0 | Tombol remote, nav bar, sheet, kartu device, dialog |
| `GlassMaterial.clear` | `CLEAR` | 0.35 | 0.16 | tidak | `#FFFFFF` @ 8% (`0x14FFFFFF`) | 1.2 | **Overlay di atas layar mirror TV** (video tetap terlihat) |
| `GlassMaterial.opaque` | fallback aksesibilitas | — | — | — | Solid `#2A2A2E` (gelap) / `#F2F2F6` (terang) + border 1px | — | High contrast, reduce transparency, perangkat lemah |

Saat kaca berada di atas backdrop terang (`overLight`), tint berganti ke `#000000` @ 20% (`0x33000000`) dan konten di atasnya berubah ke tinta gelap.

---

## 3. Color Palette & Roles

Netral berbasis Zinc dingin (satu keluarga, tidak dicampur abu-abu hangat), dengan **satu aksen**.

### 3.1 Tema Gelap (default)

| Nama | Nilai | Peran |
|---|---|---|
| **Living Room Night** | `#0B0B0E` | Kanvas dasar di bawah backdrop ambient. Bukan hitam murni |
| **Deep Zinc** | `#16161A` | Permukaan solid: daftar panjang, halaman Settings |
| **Opaque Glass Dark** | `#2A2A2E` | Fill untuk material opaque |
| **Glass Ink** | `#FFFFFF` | Ikon dan label di atas kaca gelap |
| **Glass Ink Muted** | `#FFFFFF` @ 72% (`0xB8FFFFFF`) | Item tab tidak aktif, teks sekunder di atas kaca |
| **Hairline** | `#FFFFFF` @ 25% (`0x40FFFFFF`) | Border material opaque, divider di dalam panel kaca |
| **Signal Blue** (aksen) | `#4A8FE7` | Satu-satunya aksen: tab aktif, chip terpilih (tint 40%), fokus, status "Terhubung", slider aktif |

### 3.2 Tema Terang

| Nama | Nilai | Peran |
|---|---|---|
| **Paper Mist** | `#EEF0F4` | Kanvas dasar |
| **Opaque Glass Light** | `#F2F2F6` | Fill material opaque |
| **Dark Ink** | `#000000` @ 87% (`0xDE000000`) | Konten di atas kaca terang (sama dengan `OVER_LIGHT_TEXT` referensi) |
| **Dark Ink Muted** | `#000000` @ 55% (`0x8C000000`) | Tab tidak aktif |
| **Hairline Light** | `#000000` @ 20% (`0x33000000`) | Border opaque |

### 3.3 Warna Status (hanya titik/ikon kecil, tidak pernah sebagai fill besar)

| Nama | Nilai | Peran |
|---|---|---|
| **Link Green** | `#3FB37F` | Terhubung |
| **Amber Wait** | `#E0A43A` | Menunggu pairing / otorisasi |
| **Signal Lost** | `#E5534B` | Terputus / error |

### 3.4 Backdrop Ambient
Saat mirror tidak aktif, kaca tetap butuh detail untuk dibiaskan:
- **Ambient TV**: frame terakhir dari mirror (atau screenshot ADB), diperbesar 1.4×, di-blur 40px, saturasi 120%, digelapkan 35%. Diperbarui perlahan dengan crossfade 600 ms.
- **Ambient default** (belum ada frame): gambar abstrak bertekstur dengan bentuk organik, cahaya lembut, dan grain halus, dalam palet Zinc + Signal Blue redup. **Bukan gradien polos.**

---

## 4. Typography

| Peran | Font | Ukuran / Bobot | Catatan |
|---|---|---|---|
| Display (nama TV di header) | **Geist** | 28 / SemiBold, tracking −0.5 | Hierarki dari bobot, bukan dari ukuran besar |
| Title (judul sheet / section) | Geist | 20 / SemiBold, tracking −0.2 | |
| Body | Geist | 15 / Regular, line-height 1.45 | Maks 65 karakter per baris |
| Label tombol | Geist | 13 / Medium | Label di bawah ikon tab: 11 / Medium |
| Mono (IP, port, bitrate, FPS, latensi, PIN) | **Geist Mono** | 13 / Medium | Semua angka teknis. PIN pairing: 32 / Medium, tracking +6 |

- Font dibundel di `assets/fonts/` (lisensi OFL) agar tampilan sama di ketiga platform.
- Ukuran mengikuti `MediaQuery.textScaler`, dan layout tidak boleh pecah sampai 1.3×.
- **Dilarang:** Inter, Roboto default, serif apa pun.

---

## 5. Shape, Spacing & Elevation

### 5.1 Radius
| Token | Nilai | Dipakai |
|---|---|---|
| `radius.pill` | 999 (kapsul) | Tombol, chip, toast, tab bar, nav pill |
| `radius.lens` | lingkaran penuh | D-pad ring, tombol OK, FAB |
| `radius.panel` | 28 | Sheet, panel remote desktop, list group |
| `radius.inner` | 16 | Item di dalam panel (`glassInnerCornerRadius`) |
| `radius.mirror` | 20 | Bingkai layar mirror |

> [!NOTE]
> Referensi masih memakai sudut lingkaran (belum superellipse). Kita ikuti dulu; continuous corner dapat ditambahkan di SDF nanti.

### 5.2 Spacing
Skala 4pt: `4, 8, 12, 16, 20, 24, 32, 40, 56`.
- Jarak antar kaca minimal **8**. Kaca yang terlalu rapat terlihat menyatu, kecuali memang sengaja di-*blend* (lihat §7.10).
- Padding halaman: 20 (HP), 32 (desktop).
- Target sentuh minimal **48×48**. Tombol remote utama **56–64**.

### 5.3 Elevation
- **Tidak ada drop shadow Material.** Kedalaman kaca datang dari refraksi, rim highlight, dan blur.
- Boleh ada *contact shadow* sangat halus di bawah kaca yang mengapung di atas mirror: `#000000` @ 18%, blur 24, offset y 8.
- Urutan lapisan (Z):
  1. Kanvas
  2. Backdrop ambient / layar mirror
  3. Kaca kontrol
  4. Sheet / dialog kaca, dengan scrim `#000000` @ 32% (`DEFAULT_DIM`) dan blur backdrop 0.6
  5. Toast

---

## 6. Ikonografi
- Set ikon outline 1.75px, sudut membulat, ukuran 24 (FAB/tombol), 26 (tab), 20 (toast/chip). Contoh: Lucide/Phosphor dalam satu set yang konsisten.
- Ikon di atas kaca memakai `Glass Ink` / `Dark Ink` dan ikut adaptive tint. **Ikon tidak pernah berwarna-warni.**
- Tanpa emoji di UI.

---

## 7. Komponen

Semua komponen dibangun di atas satu primitive `LiquidGlass` (§9). Ukuran diambil dari komponen referensi, lalu disesuaikan untuk remote.

### 7.1 `GlassButton` (← `LiquidGlassButton`)
- Kapsul, padding horizontal 26 / vertikal 14, label 13 Medium.
- Varian: **ikon saja** (lingkaran 56), **ikon + label** (kapsul), **aksen** (tint Signal Blue 30% di material regular).
- Tekan: press liquid (§2) + scale 0.95. Haptic ringan di Android.
- Disabled: opasitas konten 38%, kaca tetap ada, tanpa press.

### 7.2 `GlassDPad` (khusus remote)
- Satu lensa cincin berdiameter **232** (HP) / 260 (desktop), material regular.
- Empat zona arah ditandai chevron kecil, dan zona yang ditekan mendapat press bulge **tepat di bawah jari** (uniform `touchPoint`).
- Tombol **OK** di tengah: lensa terpisah berdiameter 88, jarak 12 dari cincin.
- Long-press: setelah 450 ms masuk mode repeat (8 Hz) dengan pulse highlight halus.
- Swipe di permukaan D-pad = navigasi arah (mode touchpad).

### 7.3 `GlassTabBar` (← `LiquidGlassTabBar`)
- Kapsul mengapung di bawah (HP), padding 4. Item: ikon 26 + label 11, padding 2/7.
- **Droplet**: indikator kaca di belakang item aktif. Saat pindah tab, droplet meregang secara horizontal dan memipih vertikal (`scaleY = 1 − stretch × 0.55`) selama **380 ms**. Saat jari menahan dan menggeser, droplet ikut jari dengan scale 1.06.
- Warna aktif: `Glass Ink` (atau Signal Blue bila diatur); tidak aktif: `Glass Ink Muted`.
- Tab HP: **Remote · Mirror · Apps · Devices**.

### 7.4 `GlassFab` (← `LiquidGlassFab`)
- Lingkaran 56, ikon 24. Dipakai untuk "Tambah TV" dan "Keyboard" di halaman Remote.

### 7.5 `GlassChip` (← `LiquidGlassChip`)
- Tinggi 32, ikon 18, padding 14 (8 bila ada ikon).
- Terpilih: tint Signal Blue 40% (`0x66` + aksen), ikon centang muncul dalam 160 ms.
- Dipakai untuk preset kualitas mirror (**Hemat / Seimbang / Tajam**), filter jalur (ATV / ADB), dan app favorit.

### 7.6 `GlassListGroup` (← `LiquidGlassListGroup`)
- Gaya **merged**: satu panel kaca radius 28 dengan item di dalamnya dipisah hairline. Gaya **separated**: kartu kaca terpisah dengan jarak 8.
- Item: ikon leading, headline 15, supporting text 13 Muted, trailing (teks mono / chevron / switch).
- Dipakai untuk daftar TV, Settings, dan info perangkat. Daftar app yang panjang memakai **separated** di atas permukaan solid `Deep Zinc`, bukan kaca per item.

### 7.7 `GlassToast` (← `LiquidGlassToast`)
- Kapsul, tinggi minimal 44, padding 18/12, ikon 20, teks maks lebar 320, `blurAmount 0.25`.
- Masuk 260 ms (scale 0.94→1, slide 24), keluar 180 ms (scale ke 0.94). Durasi 2000 / 3500 ms.
- Posisi: 64 dari bawah (di atas tab bar). Contoh: "Terhubung ke Living Room TV", "Screenshot disimpan".

### 7.8 `GlassSheet` & `GlassDialog` (← `LiquidGlassDialogBuilder`)
- Lebar maks 380, radius 28, scrim 32%, blur backdrop 0.6.
- Masuk 250 ms (scale 0.86→1), keluar 150 ms (scale ke 0.88).
- **PIN Pairing Sheet**: enam kotak karakter hex dalam Geist Mono 32, keyboard hex kustom (0–9, A–F) dari tombol kaca kecil, dan validasi checksum lokal sebelum dikirim (kotak bergetar 3× bila salah).
- **Otorisasi ADB**: ilustrasi dialog "Allow debugging" di TV, status Amber Wait berdenyut, tombol "Coba lagi".

### 7.9 `GlassSlider` & `GlassSwitch`
- Track kaca clear tinggi 6, thumb lensa 28 yang membesar ke 34 saat di-drag (press liquid aktif).
- Slider volume vertikal (gaya Control Center referensi): kapsul 72×180, fill putih 90% naik dari bawah, ikon speaker di dasar.
- Switch: track 52×32, thumb lensa; on = tint Signal Blue.

### 7.10 `GlassCluster` (liquid blend / smin)
- Dua atau tiga kaca yang berdekatan dirender dalam satu shader, dan tepinya menyatu cair (`smin`, smoothing 24).
- Dipakai pada **cluster Volume** (`− | mute | +`) dan **cluster Media** (`⏮ ⏯ ⏭`): jaraknya 0, tampak seperti satu tetesan yang menggembung di tombol yang ditekan.

### 7.11 `MirrorFrame` & Overlay
- Layar mirror dalam bingkai radius 20, rasio mengikuti stream (biasanya 16:9). Letterbox diisi ambient blur dari frame itu sendiri.
- Overlay di atas mirror **hanya memakai material clear**: bar atas (nama TV, FPS/latensi mono, tombol fullscreen) dan dock remote mini (Back, Home, D-pad kecil, Volume).
- Overlay hilang otomatis setelah 3 detik tanpa interaksi (fade 200 ms) dan muncul lagi saat disentuh di area tepi.
- Statistik (`60 fps · 42 ms · 7.8 Mbps`) memakai Geist Mono 11.

### 7.12 `DeviceCard`
- List item kaca: ikon TV, nama (15 SemiBold), IP:port (mono 13 Muted), dan badge jalur `ATV` / `ADB` / `MIRROR` (chip mini 20 tinggi, outline hairline, aktif = tint aksen).
- Status dot di kiri nama (Link Green / Amber Wait / Signal Lost).

### 7.13 Loading, Empty, Error
- **Loading discovery**: skeleton kartu device dengan shimmer lewat rim highlight yang bergeser (bukan spinner).
- **Loading mirror**: bingkai mirror berisi ambient blur dan teks mono "Menyiapkan scrcpy… push server / memulai / menunggu frame" (langkah aktual).
- **Empty (belum ada TV)**: ilustrasi TV + gelombang Wi-Fi, dengan dua aksi: "Pindai jaringan" (primer) dan "Masukkan IP".
- **Error**: inline di panel terkait, warna Signal Lost hanya pada ikon + judul, serta aksi pemulihan yang jelas ("Pair ulang", "Izinkan di TV", "Turunkan kualitas").

---

## 8. Layout Layar

### 8.1 HP (lebar < 600) — tab bar bawah

```
┌──────────────────────────┐
│ ● Living Room TV    ⌄  ⚙ │  ← header: nama TV (Display), status dot, switch device
│  [ATV] [ADB]             │  ← badge jalur
│                          │
│      ⏻          ⌨        │  ← power (kiri), keyboard (kanan)
│                          │
│        ╭──────╮          │
│     ╭──┤  ▲   ├──╮       │
│     │◀ │ (OK) │ ▶│       │  ← GlassDPad 232 + OK 88
│     ╰──┤  ▼   ├──╯       │
│        ╰──────╯          │
│                          │
│   ↩ Back   ⌂ Home   ☰    │  ← GlassButton ikon 56
│                          │
│  ╭ − │ 🔇 │ + ╮ ╭⏮ ⏯ ⏭╮   │  ← GlassCluster volume & media
│                          │
│ ╭ Remote  Mirror  Apps  Devices ╮ │  ← GlassTabBar + droplet
└──────────────────────────┘
```
- Backdrop: Ambient TV.
- Tab **Mirror** di HP: mirror memenuhi lebar (portrait) atau fullscreen (landscape) dengan overlay clear.

### 8.2 Desktop / Tablet (lebar ≥ 900) — split view

```
┌───────────────────────────────────────────────────────────┐
│ ◉ Living Room TV · 192.168.1.20      60fps·42ms   ⛶  ⚙   │  ← top bar kaca clear
├───────────────────────────────────────────┬───────────────┤
│                                           │  ⏻        ⌨   │
│                                           │               │
│            MIRROR (16:9, radius 20)       │   GlassDPad   │
│        klik / drag / scroll = sentuh TV   │     260       │
│                                           │               │
│                                           │  ↩   ⌂   ☰    │
│                                           │  − 🔇 +       │
│                                           │  ⏮ ⏯ ⏭       │
│                                           │  [Hemat][Seimbang][Tajam] │
├───────────────────────────────────────────┴───────────────┤
│  App favorit: ( YouTube ) ( Netflix ) ( Prime ) ( + )      │
└───────────────────────────────────────────────────────────┘
```
- Panel remote kanan: satu panel kaca regular selebar 320 dengan radius 28. Tombol di dalamnya **tidak** berupa kaca kedua (sesuai prinsip kaca tidak di atas kaca). Tombol di dalam panel memakai gaya *inner*: fill `#FFFFFF` @ 8%, highlight tepi tipis, dan press menggembung.
- Sidebar Devices bisa dilipat (lebar 280) di sebelah kiri pada lebar ≥ 1200.
- Keyboard fisik selalu aktif (shortcut ditampilkan sebagai hint mono kecil di tooltip).

### 8.3 Tablet / lebar 600–900
Remote dan mirror bertumpuk vertikal: mirror di atas (16:9 penuh lebar), D-pad serta cluster di bawah. Tab bar tetap ada.

---

## 9. Implementasi di Flutter

Repo referensi berbasis Android View (Kotlin + AGSL + C++ NEON), jadi **tidak bisa dipakai langsung** di Flutter. Model optiknya di-port ke package internal:

```
packages/liquid_glass/
├── lib/
│   ├── liquid_glass.dart          # LiquidGlass, GlassMaterial, GlassTheme
│   ├── src/lens_renderer.dart     # FragmentProgram + uniform
│   ├── src/backdrop_luminance.dart
│   ├── src/light_source.dart      # cahaya tetap / sensor (Android)
│   ├── src/press_controller.dart
│   └── widgets/                   # GlassButton, GlassDPad, GlassTabBar, ...
└── shaders/
    ├── liquid_lens.frag           # port LENS_AGSL ke GLSL (Flutter fragment shader)
    └── vibrancy.frag
```

### 9.1 API Primitive

```dart
LiquidGlass(
  material: GlassMaterial.regular,
  shape: const GlassShape.pill(),        // .circle(), .rounded(28)
  bevelWidth: 48,
  refractionHeight: 160,
  refractionFalloff: 2,
  dispersion: 0.10,
  blurAmount: 0.0625,
  saturation: 1.4,
  adaptiveTint: true,
  onAppearanceChanged: (overLight) {},   // ganti warna konten
  child: Icon(LucideIcons.house),
)
```

`GlassTheme` (InheritedWidget) menyimpan token default, mode tier rendering, dan arah cahaya global sehingga semua kaca memakai sumber cahaya yang sama.

### 9.2 Tier Rendering
Sama seperti referensi yang punya tiga pipeline + fallback:

| Tier | Kondisi | Teknik Flutter | Fitur |
|---|---|---|---|
| **A — Lens** | Impeller aktif (Android, macOS) | `BackdropFilter` + `ImageFilter.shader(liquid_lens.frag)` dengan blur di-compose sebelumnya; `BackdropGroup` untuk berbagi capture antar kaca | Seluruh model optik §2 |
| **B — Frosted** | Renderer tanpa dukungan shader backdrop (mis. Linux/Skia), atau shader gagal compile | `BackdropFilter(ImageFilter.blur)` + `ColorFilter.matrix` saturasi + rim highlight via `CustomPainter` (gradien sweep dua lobus 30°/210°) + press scale | Blur, vibrancy linear, rim, press |
| **C — Opaque** | High contrast / reduce transparency / mode hemat yang dipaksa pengguna | `DecoratedBox` solid `Opaque Glass` + border hairline | Keterbacaan maksimal |

- Deteksi tier sekali saat start. Kalau shader gagal compile, aplikasi **turun permanen ke Tier B** tanpa crash (sama seperti flag `shaderBroken` di referensi).
- Settings → Tampilan: **Otomatis / Lens / Frosted / Opaque**.

### 9.3 Aturan Performa
- **Uniform dikuantisasi** (cahaya 0.005, blur 0.5px, press 0.01), dan shader hanya dibangun ulang saat nilai berubah.
- Di atas **video mirror 60 fps**, setiap kaca di-render ulang setiap frame. Batasnya **maks 4 kaca clear** di overlay mirror, dan overlay otomatis tersembunyi (§7.11) mengurangi beban saat menonton.
- Luminance meter: downsample 24×24 tiap 350 ms, bukan per frame.
- `RepaintBoundary` di sekitar konten statis di atas kaca.
- Target: tidak ada frame drop di 60 Hz pada HP kelas menengah dengan 6 kaca + mirror 1080p.

---

## 10. Motion & Interaction

| Token | Nilai | Dipakai |
|---|---|---|
| `spring.default` | stiffness 400, damping 30, mass 1 | Press release, thumb slider |
| `spring.droplet` | stiffness 260, damping 22 | Droplet tab bar (≈ 380 ms) |
| `dur.press` | 180 ms in / 320 ms out | Press liquid |
| `dur.toast` | 260 in / 180 out | Toast |
| `dur.dialog` | 250 in / 150 out | Sheet/dialog |
| `dur.chipCheck` | 160 | Centang chip |
| `dur.overlayFade` | 200 | Overlay mirror |
| `dur.ambient` | 600 crossfade | Backdrop ambient |
| `ease.standard` | `Curves.easeOutCubic` | Fade, slide |

- Animasi hanya pada transform, opasitas, dan uniform shader. Tidak ada animasi pada ukuran layout.
- **Haptic** (Android): tick ringan setiap tombol, medium saat long-press mulai repeat, sukses saat pairing berhasil.
- **Sensor highlight** (opsional, Android): arah cahaya mengikuti gravitasi dengan low-pass filter, dan kembali ke default saat HP diletakkan datar. Default **mati** untuk menghemat baterai.
- Tidak ada animasi berulang tanpa alasan. Denyut hanya untuk status yang memang menunggu (Amber Wait).

---

## 11. Aksesibilitas

Mengikuti `GlassAccessibility` referensi:

| Pengaturan sistem | Respons |
|---|---|
| High contrast / Reduce transparency (macOS) | Tier C Opaque |
| Remove animations / Reduce motion | Press & droplet langsung lompat, sensor highlight mati, transisi diganti fade 100 ms |
| Battery saver | Luminance meter 1000 ms, sensor mati, mirror default preset Hemat |
| Text scale | Layout aman sampai 1.3×; di atas itu label tombol remote disembunyikan, ikon dipertahankan |

- Kontras konten di atas kaca minimal **4.5:1** terhadap rata-rata backdrop. Adaptive tint memastikan ini; Tier B/C memakai tint tetap yang sudah lolos.
- Setiap tombol remote punya `Semantics(label: 'Volume naik')`, dan D-pad mengumumkan arah.
- Navigasi keyboard penuh di desktop: fokus ditandai ring Signal Blue 2px di luar rim kaca.

---

## 12. Do & Don't

**Do**
- Taruh kaca di atas konten yang punya detail (mirror, ambient TV, gambar bertekstur).
- Gunakan material **clear** di atas video dan **regular** di tempat lain.
- Satukan tombol yang berkaitan dengan `GlassCluster`.
- Biarkan rim highlight menjadi satu-satunya "border" kaca.

**Don't**
- Kaca di atas warna polos atau gradien halus: refraksinya tidak terlihat dan kaca tampak murahan.
- Kaca di atas kaca, atau kaca per item di daftar panjang.
- Border solid tebal, drop shadow Material, atau glow neon di sekitar kaca.
- Lebih dari satu aksen, ungu/neon, teks gradien.
- Emoji, Inter, serif.
- Spinner bulat generik.
- Copy klise ("Seamless", "Next-Gen"). Pakai bahasa langsung: "Terhubung", "Izinkan di TV", "Pindai jaringan".

---

## 13. Pemetaan Referensi → Remote TV

| Referensi (Android View) | Remote TV (Flutter) |
|---|---|
| `LiquidGlassView` + `GlassLensRenderer` (AGSL) | `LiquidGlass` + `liquid_lens.frag` |
| `GlassMaterial.REGULAR / CLEAR` | `GlassMaterial.regular / clear` (+ `opaque`) |
| `BackdropLuminanceMeter` | `BackdropLuminance` (24×24, EMA, histeresis 0.60/0.45) |
| `LightSourceController` | `LightSource` (tetap 30°, opsional `sensors_plus`) |
| `GlassAccessibility` | `GlassTheme.tier` + `MediaQuery` accessibility flags |
| `LiquidGlassButton / Fab / Chip` | `GlassButton / GlassFab / GlassChip` |
| `LiquidGlassTabBar` (droplet) | `GlassTabBar` |
| `LiquidGlassListItem / ListGroup` | `GlassListGroup` |
| `LiquidGlassToast` | `GlassToast` |
| `LiquidGlassDialogBuilder` | `GlassSheet` / `GlassDialog` |
| `setSecondaryShape` (smin) | `GlassCluster` |
| `ScrollEdgeBlurView` | `ScrollEdgeBlur` (header/tab bar di atas daftar Apps) |
| Control Center replica (slider) | `GlassSlider` volume vertikal |
