# Daftar Fitur — Remote TV

Legenda prioritas: **P0** = MVP, **P1** = rilis 1.0, **P2** = setelah 1.0.
Legenda jalur: **ATV** = Android TV Remote Protocol v2, **ADB** = ADB over Wi-Fi, **SCR** = scrcpy (butuh ADB).

## 1. Perangkat & Koneksi

| Fitur | Jalur | Prioritas |
|---|---|---|
| Scan otomatis TV di jaringan (mDNS) | ATV, ADB | P0 |
| Tambah TV manual via IP (+ port) | ATV, ADB | P0 |
| Pairing PIN 6 digit di layar TV | ATV | P0 |
| Otorisasi ADB ("Allow debugging" di TV) dengan kunci tersimpan | ADB | P0 |
| Daftar TV tersimpan, rename, hapus/lupakan | — | P0 |
| Auto-reconnect ke TV terakhir saat app dibuka | ATV, ADB | P1 |
| Indikator status koneksi per jalur (ATV / ADB / Mirror) | — | P0 |
| Wake-on-LAN untuk menyalakan TV dari kondisi mati | — | P2 |
| Wireless debugging Android 11+ (pairing code, TLS) | ADB | P2 |
| Subnet scan fallback (port 6466 / 5555) | ATV, ADB | P1 |

## 2. Remote Control

| Fitur | Jalur | Prioritas |
|---|---|---|
| D-pad (atas/bawah/kiri/kanan) + OK | ATV, ADB, SCR | P0 |
| Back, Home, Menu, Recent apps | ATV, ADB, SCR | P0 |
| Volume +/−, Mute | ATV, ADB, SCR | P0 |
| Power / Sleep / Wake | ATV, ADB, SCR | P0 |
| Media: Play/Pause, Next, Prev, Rewind, Fast-forward | ATV, ADB, SCR | P0 |
| Long-press tombol (mis. long-press OK/Home) | ATV, SCR | P1 |
| Touchpad mode (swipe → D-pad, tap → OK) | semua | P1 |
| Numpad 0–9, Channel +/−, Input/Source, Settings | ATV, ADB | P1 |
| Tombol Assistant / Search | ATV, ADB | P2 |
| Haptic feedback (Android) | — | P1 |
| Kontrol pakai keyboard fisik (desktop) | semua | P0 |
| Shortcut keyboard global & gamepad | semua | P2 |
| Indikator volume TV real-time | ATV | P1 |

## 3. Input Teks

| Fitur | Jalur | Prioritas |
|---|---|---|
| Kirim teks ke kolom input di TV | ATV (IME), SCR, ADB | P0 |
| Keyboard muncul otomatis saat TV meminta input | ATV | P1 |
| Sinkron clipboard HP/PC ↔ TV | SCR | P1 |
| Dukungan karakter Unicode / emoji | ATV, SCR | P1 |

## 4. Mirror Layar (scrcpy)

| Fitur | Jalur | Prioritas |
|---|---|---|
| Tampilkan layar TV real-time di halaman app | SCR | P0 |
| Tap/klik & drag langsung di layar mirror | SCR | P0 |
| Scroll (mouse wheel / dua jari) | SCR | P1 |
| Pengaturan kualitas: resolusi maks, bitrate, FPS | SCR | P0 |
| Preset kualitas (Hemat / Seimbang / Tajam) | SCR | P1 |
| Mode layar penuh (desktop & HP landscape) | SCR | P1 |
| Overlay remote di atas layar mirror | SCR | P1 |
| Matikan layar TV fisik saat mirror (hemat panel) | SCR | P2 |
| Statistik: FPS, latensi, bitrate | SCR | P1 |
| Audio TV diputar di perangkat (Android 11+) | SCR | P2 |
| Rekam layar ke file MP4 | SCR | P2 |
| Codec H.265 / AV1 bila didukung | SCR | P2 |

## 5. Aplikasi di TV

| Fitur | Jalur | Prioritas |
|---|---|---|
| Daftar aplikasi terpasang (nama + paket) | ADB | P1 |
| Buka aplikasi dari app | ADB, ATV (app link) | P1 |
| Favorit aplikasi (Netflix, YouTube, dll) di halaman remote | ATV, ADB | P1 |
| Force stop / clear data / uninstall | ADB | P2 |
| Install APK dari HP/PC ke TV | ADB | P2 |

## 6. Tools (Power User)

| Fitur | Jalur | Prioritas |
|---|---|---|
| Screenshot TV & simpan/bagikan | ADB | P1 |
| Info perangkat (model, Android, resolusi, IP, storage) | ADB | P1 |
| Terminal shell ADB interaktif | ADB | P2 |
| Kirim file ke TV / ambil file dari TV | ADB | P2 |
| Matikan ADB over Wi-Fi dari app | ADB | P1 |

## 7. UX & Platform

| Fitur | Platform | Prioritas |
|---|---|---|
| Layout adaptif: HP (tab) vs desktop/tablet (split view) | semua | P0 |
| Tema gelap/terang | semua | P1 |
| Onboarding cara mengaktifkan Developer Options & ADB di TV | semua | P0 |
| Bahasa Indonesia & Inggris | semua | P1 |
| Quick Settings Tile & notifikasi remote mini | Android | P2 |
| Widget home screen | Android | P2 |
| Menu tray / always-on-top window | Linux, macOS | P2 |

## 8. Matriks Kemampuan per Jalur

| Kemampuan | ATV saja | ADB saja | ADB + scrcpy |
|---|:---:|:---:|:---:|
| Perlu aktifkan Developer Options | ❌ | ✅ | ✅ |
| Tombol remote | ✅ | ✅ (lebih lambat) | ✅ (cepat) |
| Volume & power | ✅ | ✅ | ✅ |
| Ketik teks | ✅ | ✅ (ASCII) | ✅ |
| Buka app | ✅ (via link) | ✅ | ✅ |
| Lihat layar TV | ❌ | ⚠️ screenshot | ✅ real-time |
| Sentuh di layar | ❌ | ❌ | ✅ |
| Install APK / shell | ❌ | ✅ | ✅ |
