# Arsitektur Sistem — Remote TV

Aplikasi Flutter (Android, Linux, macOS) untuk mengontrol Android TV lewat Wi-Fi **tanpa menginstall aplikasi apa pun di TV**, dengan dua jalur koneksi:

| Jalur | Syarat di TV | Kemampuan |
|---|---|---|
| **ATV Remote Protocol v2** | Tidak ada (cukup pairing PIN di layar TV) | Tombol remote, volume, power, keyboard/IME, buka app via deep link |
| **ADB over Wi-Fi + scrcpy** | Developer Options → Network/Wireless debugging aktif | Semua di atas + **mirror layar TV di dalam app**, sentuh/klik di layar, shell, install APK, screenshot |

> [!NOTE]
> scrcpy tidak menginstall APK. `scrcpy-server.jar` di-push sementara ke `/data/local/tmp` lalu dijalankan via `app_process`, dan berhenti saat sesi ditutup.

---

## 1. Gambaran Besar

```mermaid
flowchart LR
    subgraph App["Flutter App (Android / Linux / macOS)"]
        UI["UI Layer<br/>Riverpod + go_router"]
        SM["Session Manager"]
        DISC["Discovery (mDNS)"]
        ATV["atv_remote<br/>(pure Dart)"]
        ADB["adb_dart<br/>(pure Dart)"]
        SCR["scrcpy_client<br/>(pure Dart)"]
        VID["scrcpy_video plugin<br/>(native decoder)"]
        STORE["Storage<br/>(secure keys + device list)"]
    end

    subgraph TV["Android TV"]
        P6467["Pairing :6467 (TLS)"]
        P6466["Remote :6466 (TLS)"]
        P5555["adbd :5555"]
        SRV["scrcpy-server (app_process)"]
    end

    UI --> SM
    SM --> DISC
    SM --> ATV
    SM --> ADB
    ADB --> SCR
    SCR -- "H.264 NAL units" --> VID
    VID -- "Texture ID" --> UI
    ATV --> P6467
    ATV --> P6466
    ADB --> P5555
    P5555 --> SRV
    SM --> STORE
```

Prinsip utama:
- **Seluruh logika protokol ditulis dalam Dart murni** (`dart:io` Socket/SecureSocket), sehingga identik di semua OS dan **tidak bergantung pada binary `adb` / `scrcpy` eksternal** (wajib untuk Android).
- **Hanya decoding video yang native**, karena butuh hardware decoder dan Flutter `Texture` agar latensi rendah.

---

## 2. Struktur Repository

```
Remote-TV/
├── app/                          # Aplikasi Flutter utama
│   ├── lib/
│   │   ├── main.dart
│   │   ├── core/                 # theme, router, logging, utils
│   │   ├── data/                 # repository: devices, keys, settings
│   │   ├── domain/               # model: TvDevice, Session, RemoteKey, Capability
│   │   ├── services/
│   │   │   ├── discovery/        # mDNS + scan manual IP
│   │   │   ├── session/          # SessionManager, TvController (abstraksi)
│   │   │   └── input/            # mapping keyboard fisik / gamepad → RemoteKey
│   │   └── features/
│   │       ├── devices/          # daftar TV, tambah manual, scan
│   │       ├── pairing/          # alur PIN ATV + otorisasi ADB
│   │       ├── remote/           # D-pad, media, volume, numpad, touchpad
│   │       ├── mirror/           # layar scrcpy + overlay kontrol
│   │       ├── apps/             # launcher app
│   │       ├── tools/            # shell, screenshot, install APK, info device
│   │       └── settings/
│   ├── assets/scrcpy/scrcpy-server-vX.Y.Z.jar
│   ├── android/  linux/  macos/
│   └── test/
├── packages/
│   ├── atv_remote/               # Android TV Remote Protocol v2 (pure Dart)
│   ├── adb_dart/                 # ADB client: transport, auth RSA, shell, sync, stream
│   ├── scrcpy_client/            # Peluncur server + parser stream + control message
│   ├── liquid_glass/             # Design system Liquid Glass (shader lens + widget) — lihat DESIGN.md
│   └── scrcpy_video/             # Federated plugin decoder video
│       ├── scrcpy_video/                    # API Dart (VideoDecoderController)
│       ├── scrcpy_video_platform_interface/
│       ├── scrcpy_video_android/            # Kotlin: MediaCodec
│       ├── scrcpy_video_linux/              # C++: libavcodec + FlTexture
│       └── scrcpy_video_macos/              # Swift: VideoToolbox
├── docs/
└── tool/                         # skrip: fetch scrcpy-server, generate protobuf
```

Workspace dikelola dengan **Dart pub workspaces** (atau `melos`) agar semua package dapat di-test terpisah.

---

## 3. Lapisan Aplikasi

### 3.1 Abstraksi Kontrol

```dart
enum Capability { keys, volume, power, text, appLaunch, mirror, touch, shell, installApk, screenshot }

abstract interface class TvController {
  Set<Capability> get capabilities;
  Stream<ConnectionState> get state;
  Future<void> connect();
  Future<void> disconnect();
  Future<void> sendKey(RemoteKey key, {KeyAction action = KeyAction.press});
  Future<void> sendText(String text);
  Future<void> launchApp(String uriOrPackage);
}
```

Implementasi:
- `AtvRemoteController` → `atv_remote`
- `AdbController` → `adb_dart` (`input keyevent`, `am start`, `monkey`)
- `ScrcpyController` → control socket scrcpy (lebih cepat dari `input keyevent` yang ~300 ms per perintah)

`SessionManager` memilih **jalur terbaik per kemampuan** saat beberapa jalur aktif sekaligus:

| Aksi | Prioritas |
|---|---|
| Tombol / D-pad | scrcpy control → ATV Remote → `adb shell input` |
| Volume / Power | ATV Remote → scrcpy → ADB |
| Ketik teks | ATV IME → scrcpy inject text → `adb input text` |
| Sentuh di layar | scrcpy (eksklusif) |
| Launch app | ATV app link → `adb am start` / `monkey -p` |

### 3.2 State Management
- **Riverpod** untuk DI + state (`deviceListProvider`, `sessionProvider(deviceId)`, `mirrorProvider`).
- **go_router** untuk navigasi; layout adaptif:
  - HP (lebar < 600): tab `Remote` / `Mirror` / `Apps`.
  - Desktop/tablet: split view — layar mirror di kiri, panel remote di kanan.

### 3.3 Penyimpanan
| Data | Lokasi |
|---|---|
| Daftar TV (nama, IP, MAC, port, jalur yang dipasangkan) | `shared_preferences` / `drift` |
| Sertifikat klien ATV (RSA 2048 + X.509 self-signed) | `flutter_secure_storage` |
| Kunci RSA ADB (`adbkey`) | `flutter_secure_storage` |
| Preferensi mirror (bitrate, resolusi, fps) | `shared_preferences` |

Satu identitas klien dibuat sekali per instalasi, sehingga TV hanya perlu pairing/otorisasi sekali.

---

## 4. Discovery

```mermaid
sequenceDiagram
    participant App
    participant LAN as Jaringan Lokal
    App->>LAN: mDNS query _androidtvremote2._tcp
    App->>LAN: mDNS query _adb-tls-connect._tcp / _adb._tcp
    LAN-->>App: PTR/SRV/TXT/A (nama, IP, port)
    App->>App: Gabungkan per IP → TvDevice
    Note over App: Fallback: input IP manual,<br/>atau scan subnet port 6466/5555
```

- Package: `bonsoir` (Android/macOS/Linux via Avahi) atau `multicast_dns`.
- Android: wajib `WifiManager.MulticastLock` (method channel kecil) + permission multicast.
- Fallback manual karena beberapa router memblokir multicast.

---

## 5. Android TV Remote Protocol v2 (`packages/atv_remote`)

Protokol yang dipakai app **Google TV** di HP. Semua pesan berupa **Protobuf** dengan prefiks panjang **varint** di atas **TLS dengan sertifikat klien**.

### 5.1 Pairing (port 6467)

```mermaid
sequenceDiagram
    participant C as App (client cert)
    participant T as TV :6467
    C->>T: TLS handshake (client cert self-signed)
    C->>T: PairingRequest(service_name, client_name)
    T-->>C: PairingRequestAck
    C->>T: PairingOption(HEXADECIMAL, len 6, role INPUT)
    T-->>C: PairingOption
    C->>T: PairingConfiguration
    T-->>C: PairingConfigurationAck
    Note over T: TV menampilkan PIN 6 karakter hex
    C->>C: User input PIN
    C->>C: secret = SHA256(clientMod, clientExp, serverMod, serverExp, PIN[2..6])
    C->>C: validasi secret[0] == PIN[0..2]
    C->>T: PairingSecret(secret)
    T-->>C: PairingSecretAck → paired
```

- Sertifikat klien dibuat di Dart (`pointycastle` + `basic_utils`), dipasang via `SecurityContext.useCertificateChainBytes/usePrivateKeyBytes`.
- Sertifikat server diterima lewat `onBadCertificate` (self-signed), lalu modulus/exponent dibaca dari `SecureSocket.peerCertificate.der`.

### 5.2 Sesi Remote (port 6466)
- Handshake: `RemoteConfigure` (kode fitur + info device) ↔ `RemoteSetActive`.
- Keep-alive: balas `RemotePingRequest` dengan `RemotePingResponse` (jika tidak, TV memutus koneksi).
- Perintah:
  - `RemoteKeyInject(key_code, direction: SHORT | START_LONG | END_LONG)` — keycode Android (`KEYCODE_DPAD_*`, `KEYCODE_HOME`, `KEYCODE_MEDIA_*`, dll).
  - `RemoteImeBatchEdit` — kirim teks saat keyboard TV aktif (TV mengirim `RemoteImeShowRequest`).
  - `RemoteAppLinkLaunchRequest(app_link)` — buka app via URI / Play Store link.
  - Event dari TV: `RemoteSetVolumeLevel`, `RemoteStart` (status power), `RemoteImeKeyInject` (app yang sedang aktif).
- File `.proto` disimpan di `packages/atv_remote/proto/` dan di-generate dengan `protoc_plugin`.

---

## 6. ADB Client Dart (`packages/adb_dart`)

### 6.1 Transport
Pesan ADB: header 24 byte (`command, arg0, arg1, data_length, data_crc32, magic`) + payload.

```mermaid
sequenceDiagram
    participant C as App
    participant D as adbd :5555
    C->>D: CNXN(version, maxdata, "host::features=...")
    D-->>C: AUTH(TOKEN, 20 byte)
    C->>D: AUTH(SIGNATURE, RSA-SHA1(token))
    alt kunci belum dikenal
        D-->>C: AUTH(TOKEN)
        C->>D: AUTH(RSAPUBLICKEY, pubkey format Android)
        Note over D: Dialog "Allow USB debugging?" di TV
    end
    D-->>C: CNXN(device banner)
    C->>D: OPEN(local_id, "shell,v2,raw:...")
    D-->>C: OKAY(remote_id, local_id)
    C-->>D: WRTE / OKAY ... CLSE
```

Komponen:
- `AdbConnection` — socket TCP, framing, multiplexing stream berdasarkan `local_id/remote_id`, flow control (`OKAY` per `WRTE`, atau `delayed_ack` bila didukung).
- `AdbKeyPair` — RSA 2048, encode public key format Android (`n0inv`, `rr`, modulus little-endian, base64 + `" user@host"`).
- `AdbStream` — `Stream<Uint8List>` + `sink`.
- Service:
  - `shell(cmd)` / `shellV2` (exit code, stdout/stderr terpisah)
  - `sync` — `SEND`/`DATA`/`DONE`/`STAT` untuk push `scrcpy-server.jar`
  - `openRaw("localabstract:scrcpy_xxxxxxxx")` — **koneksi langsung ke socket scrcpy tanpa `adb forward`**
  - `install(apk)` via `exec:cmd package install -S`

### 6.2 Mode Koneksi ADB
| Mode | Versi Android TV | Status |
|---|---|---|
| Legacy TCP `:5555` (Network debugging / `adb tcpip 5555`) | Semua | **MVP** |
| Wireless debugging (TLS + pairing code SPAKE2) | Android 11+ | Fase lanjutan (butuh SPAKE2 + TLS 1.3 dengan kunci ADB) |

---

## 7. scrcpy (`packages/scrcpy_client`)

### 7.1 Alur Sesi Mirror

```mermaid
sequenceDiagram
    participant A as App
    participant ADB as adb_dart
    participant S as scrcpy-server (TV)
    participant V as scrcpy_video (native)
    A->>ADB: sync push assets/scrcpy-server.jar → /data/local/tmp/
    A->>ADB: shell: CLASSPATH=... app_process / com.genymobile.scrcpy.Server <ver> scid=xxxx tunnel_forward=true video_codec=h264 audio=false control=true max_size=1280 video_bit_rate=8M max_fps=60
    A->>ADB: openRaw localabstract:scrcpy_xxxx (video)
    S-->>A: dummy byte + device name (64B) + codec meta (id, w, h)
    A->>ADB: openRaw localabstract:scrcpy_xxxx (control)
    A->>V: create(width, height) → textureId
    loop setiap frame
        S-->>A: header 12B (PTS+flags, size) + NAL unit
        A->>V: decode(bytes, pts, isConfig, isKeyFrame)
        V-->>A: frame → Texture
    end
    A->>S: control msg (keycode / touch / text / scroll)
    A->>ADB: close stream → server berhenti
```

### 7.2 Komponen
- `ScrcpyServerLauncher` — push jar (cek ukuran/hash dulu agar tidak push ulang), bangun argumen, jalankan via shell stream, tangkap log server.
- `ScrcpyVideoStream` — parser header frame; flag `config` (SPS/PPS), `keyframe`; deteksi perubahan resolusi (rotasi / ganti display) → re-config decoder.
- `ScrcpyControl` — serialisasi control message:
  - `INJECT_KEYCODE`, `INJECT_TEXT`, `INJECT_TOUCH_EVENT` (koordinat dinormalisasi terhadap ukuran frame), `INJECT_SCROLL_EVENT`, `BACK_OR_SCREEN_ON`, `SET_DISPLAY_POWER` (mirror dengan layar TV mati), `SET_CLIPBOARD`/`GET_CLIPBOARD`.
  - Membaca device message (clipboard dari TV).
- Audio (opsional, Android 11+): socket ketiga, codec Opus/AAC → fase lanjutan.

> [!IMPORTANT]
> Versi `scrcpy-server.jar` di assets **harus sama persis** dengan versi protokol yang diimplementasikan klien (argumen pertama server adalah nomor versi). Versi di-pin di `tool/fetch_scrcpy_server.sh` dan dicek hash SHA-256-nya. scrcpy berlisensi Apache 2.0 — sertakan NOTICE.

---

## 8. Decoder Video Native (`packages/scrcpy_video`)

API Dart yang sama untuk semua platform:

```dart
class VideoDecoderController {
  Future<int> create({required int width, required int height, required VideoCodec codec});
  void decode(Uint8List data, {required int ptsUs, required bool config, required bool keyFrame});
  Future<void> resize(int width, int height);
  Future<void> dispose();
}
// UI: Texture(textureId: id) di dalam AspectRatio + GestureDetector
```

| Platform | Implementasi | Jalur ke Flutter |
|---|---|---|
| **Android** | Kotlin, `MediaCodec` (hardware, mode async, `KEY_LOW_LATENCY`) | `TextureRegistry.SurfaceProducer` → output langsung ke `Surface` (zero-copy) |
| **Linux** | C++, `libavcodec` (FFmpeg) + opsional VA-API, `sws_scale` → RGBA | `FlPixelBufferTexture` (atau `FlTextureGL` untuk zero-copy) |
| **macOS** | Swift, `VideoToolbox` `VTDecompressionSession` | `FlutterTexture.copyPixelBuffer` dari `CVPixelBuffer` (IOSurface, zero-copy) |

Transfer data Dart → native:
- Tahap awal: `MethodChannel`/`BasicMessageChannel` dengan `Uint8List` (cukup untuk 1080p60 @ 8 Mbps).
- Optimasi: **`dart:ffi`** langsung ke fungsi `decode()` native agar tanpa overhead serialisasi channel.

Target latensi end-to-end: **< 100 ms** di LAN 5 GHz.

---

## 9. Input dari Perangkat Pengguna

| Input | Pemetaan |
|---|---|
| Tap/drag di layar mirror | scrcpy `INJECT_TOUCH_EVENT` |
| Swipe di touchpad remote | D-pad (arah dominan) atau scroll |
| Keyboard fisik (desktop) | Panah → DPAD, Enter → OK, Esc → BACK, Home → HOME, huruf → teks |
| Scroll wheel | scrcpy scroll / volume (opsional) |
| Tombol volume HP (Android) | Volume TV (opsional, saat app aktif) |
| Gamepad | DPAD + A/B (fase lanjutan) |

---

## 10. Platform Spesifik

### Android
- `minSdk 24`, `targetSdk` terbaru.
- Permission: `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`; ikuti aturan *local network access* versi Android terbaru bila diwajibkan.
- Opsional: Quick Settings Tile & notifikasi remote mini (foreground service selama sesi aktif).

### Linux
- Dependensi runtime: `libavcodec`, `libswscale`, `avahi` (mDNS), GTK3.
- Distribusi: AppImage / Flatpak / `.deb` / tarball.

### macOS
- Entitlement sandbox: `com.apple.security.network.client` (dan `network.server` bila perlu).
- `Info.plist`: `NSLocalNetworkUsageDescription`, `NSBonjourServices` (`_androidtvremote2._tcp`, `_adb-tls-connect._tcp`).
- Build `.app`/`.dmg` **wajib di Mac dengan Xcode** (bisa via CI GitHub Actions `macos-latest`), notarization bila didistribusikan.

---

## 11. Keamanan

- Kunci privat (ATV cert & ADB key) hanya di secure storage (Keystore / libsecret / Keychain).
- Tidak ada server/cloud; semua komunikasi langsung di LAN.
- Peringatkan pengguna bahwa ADB over Wi-Fi membuka akses penuh ke TV untuk perangkat yang sudah diotorisasi; sediakan tombol "Matikan ADB TCP" (`adb usb` / `setprop service.adb.tcp.port -1`) dan "Lupakan perangkat".
- Log tidak menyimpan PIN maupun isi teks yang diketik.

---

## 12. Penanganan Error & Reconnect

| Situasi | Perilaku |
|---|---|
| TV sleep / Wi-Fi putus | Exponential backoff reconnect; UI menampilkan status |
| Sertifikat ATV ditolak (TV di-reset) | Arahkan ulang ke alur pairing |
| ADB `unauthorized` | Tampilkan instruksi "Izinkan di layar TV" + tunggu |
| scrcpy server crash / versi tidak cocok | Tampilkan log server, fallback ke mode remote saja |
| Resolusi berubah | Re-create decoder dengan ukuran baru |
| App ke background (Android) | Hentikan mirror, pertahankan sesi remote (opsional) |

---

## 13. Strategi Testing

- **Unit test** (pure Dart): framing ADB, encode pubkey ADB, perhitungan secret ATV, parser frame scrcpy, serialisasi control message — memakai vektor byte dari implementasi referensi.
- **Fake server**: TCP server lokal yang meniru adbd & ATV (pairing/remote) untuk integration test tanpa TV.
- **Golden/widget test** untuk layout remote HP & desktop.
- **Uji perangkat nyata**: matriks Android TV 9 / 10 / 11 / 12 / 14 (Google TV, Mi Box, Chromecast with Google TV, Sony/TCL).
- Perbandingan dengan `adb` & `scrcpy` desktop yang terpasang di mesin dev sebagai referensi perilaku.
