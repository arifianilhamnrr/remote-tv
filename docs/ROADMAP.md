# Roadmap & Rencana Implementasi — Remote TV

## Fase 0 — Setup Environment & Kerangka (± 1–2 hari)
- [ ] Install Flutter SDK (stable) + Dart; `flutter doctor` hijau untuk Android & Linux.
- [ ] Lengkapi Android SDK: `platforms;android-<terbaru>`, `cmdline-tools`, terima lisensi.
- [ ] Dependensi Linux: `gtk3`, `ffmpeg` (libavcodec/libswscale dev), `avahi`.
- [ ] Scaffold `app/` (`flutter create --platforms=android,linux,macos`).
- [ ] Scaffold package: `atv_remote`, `adb_dart`, `scrcpy_client`, `scrcpy_video` (federated).
- [ ] Pub workspace, lint (`very_good_analysis` / `flutter_lints`), CI (analyze + test).
- [ ] `tool/fetch_scrcpy_server.sh` — unduh `scrcpy-server` versi ter-pin + verifikasi SHA-256.

**Selesai bila:** app kosong jalan di Android & Linux, CI hijau.

## Fase 1 — ADB Client Dart (± 4–6 hari)
- [ ] Framing pesan + CRC, `CNXN`, multiplexing stream.
- [ ] RSA key + encode public key format Android, alur `AUTH`.
- [ ] `shell`, `shell,v2`, `sync push/stat`, `openRaw(localabstract:...)`.
- [ ] Unit test vektor byte + uji ke TV/emulator nyata (`adb tcpip 5555`).

**Selesai bila:** dari app bisa konek ke TV, otorisasi, dan menjalankan `input keyevent 3` (Home).

## Fase 2 — Remote via ADB + UI Dasar (± 3–4 hari)
- [ ] Domain model, `TvController`, `SessionManager`, storage perangkat & kunci.
- [ ] Halaman Devices (tambah manual IP), Onboarding aktivasi ADB.
- [ ] Halaman Remote: D-pad, OK, Back, Home, volume, power, media.
- [ ] Kirim teks via `input text`.
- [ ] Package `liquid_glass` Tier B (frosted) + Tier C (opaque) dan komponen dasar: `GlassButton`, `GlassDPad`, `GlassTabBar`, `GlassToast` (lihat [DESIGN.md](DESIGN.md)).

**Selesai bila (MVP-1):** TV bisa dikontrol penuh lewat ADB dari Android & Linux.

## Fase 3 — Mirror scrcpy (± 7–10 hari) ⭐ inti
- [ ] `ScrcpyServerLauncher` (push + jalankan + log).
- [ ] Parser stream video + control message.
- [ ] Decoder **Linux** (libavcodec → `FlPixelBufferTexture`).
- [ ] Decoder **Android** (MediaCodec → `SurfaceProducer`).
- [ ] Halaman Mirror: `Texture` + gesture → touch event, pengaturan bitrate/resolusi/FPS.
- [ ] Pindahkan tombol remote ke control socket scrcpy saat mirror aktif.

**Selesai bila (MVP-2):** layar TV tampil < 100–150 ms latensi dan bisa diklik di Android & Linux.

## Fase 4 — Android TV Remote Protocol v2 (± 5–7 hari)
- [ ] Generate kelas Dart dari file `.proto` pairing & remote.
- [ ] Pembuatan sertifikat klien + simpan aman.
- [ ] Alur pairing PIN + UI dialog PIN.
- [ ] Sesi remote: configure, ping/pong, key inject (short/long), volume event, IME, app link.
- [ ] Integrasi ke `SessionManager` (pemilihan jalur otomatis).

**Selesai bila:** TV bisa dikontrol tanpa Developer Options.

## Fase 5 — Discovery, macOS & Polish (± 5–7 hari)
- [ ] mDNS discovery (+ MulticastLock Android) + subnet scan fallback.
- [ ] Decoder **macOS** (VideoToolbox) + entitlement & Local Network permission — build/test di Mac atau CI `macos-latest`.
- [ ] Layout adaptif desktop (split view), keyboard shortcut, fullscreen.
- [ ] Liquid Glass Tier A: port shader lens (`liquid_lens.frag`), adaptive tint, press liquid, `GlassCluster`, backdrop ambient dari frame TV.
- [ ] Auto-reconnect, error state, i18n (ID/EN), tema.
- [ ] Launcher aplikasi, screenshot, info perangkat, clipboard sync.

**Selesai bila (v1.0):** seluruh fitur P0 + P1 di `FEATURES.md` berjalan di 3 platform.

## Fase 6 — Lanjutan (P2)
- Audio forwarding, rekam layar, H.265/AV1.
- Wireless debugging Android 11+ (SPAKE2 pairing + TLS).
- Install APK, shell interaktif, file transfer.
- Wake-on-LAN, Quick Settings Tile, widget, tray desktop, gamepad.
- Optimasi `dart:ffi` jalur decode, zero-copy GL di Linux.

## Distribusi
| Platform | Format | Catatan |
|---|---|---|
| Android | APK (release signed), opsional Play Store / F-Droid | Play Store: perhatikan kebijakan terkait ADB |
| Linux | AppImage, `.deb`, Flatpak | Bundle/declare libavcodec |
| macOS | `.dmg` (signed + notarized) | Build di Mac/CI |

## Risiko & Mitigasi
| Risiko | Dampak | Mitigasi |
|---|---|---|
| Protokol scrcpy berubah antar versi | Mirror gagal | Pin versi server, test kontrak per upgrade |
| Beberapa TV (vendor) mematikan Network debugging di 5555 | ADB tidak bisa | Dukung Wireless debugging (Fase 6), tetap ada jalur ATV |
| Router memblokir multicast | Discovery gagal | Input IP manual + subnet scan |
| Performa decode software di Linux lemah | Lag | VA-API, turunkan resolusi default (1280px) |
| Perubahan detail protokol ATV v2 (tidak resmi) | Pairing gagal | Isolasi di package, rujuk implementasi open-source yang aktif |
| macOS tidak bisa di-build dari Linux | Rilis tertunda | GitHub Actions runner macOS |

## Estimasi Total
± **5–7 minggu** kerja satu developer untuk v1.0 (Fase 0–5).
