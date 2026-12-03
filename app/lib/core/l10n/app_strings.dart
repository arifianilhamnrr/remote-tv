/// Bilingual strings (`id` default, `en`) following concise, cliché-free UX copy.
final class AppStrings {
  const AppStrings(this.localeCode);

  final String localeCode;
  bool get isId => localeCode == 'id';

  String get appTitle => 'Remote TV';

  // Tabs
  String get tabRemote => 'Remote';
  String get tabMirror => 'Mirror';
  String get tabApps => isId ? 'Aplikasi' : 'Apps';
  String get tabDevices => isId ? 'Perangkat' : 'Devices';

  // Devices
  String get scanNetwork => isId ? 'Pindai jaringan' : 'Scan network';
  String get scanning => isId ? 'Memindai…' : 'Scanning…';
  String get subnetScan => isId ? 'Pindai subnet' : 'Subnet scan';
  String get addIp => isId ? 'Masukkan IP' : 'Add by IP';
  String get noTvTitle => isId ? 'Belum ada TV tersimpan' : 'No saved TVs yet';
  String get noTvBody => isId
      ? 'Pindai Wi-Fi lokal atau masukkan alamat IP Android TV untuk mulai mengontrol.'
      : 'Scan your local Wi-Fi or enter your Android TV IP address to connect.';
  String get discoveredHeading =>
      isId ? 'Ditemukan di jaringan' : 'Discovered on network';
  String get savedHeading => isId ? 'TV tersimpan' : 'Saved TVs';
  String get connect => isId ? 'Hubungkan' : 'Connect';
  String get disconnect => isId ? 'Putuskan' : 'Disconnect';
  String get rename => isId ? 'Ubah nama' : 'Rename';
  String get forget => isId ? 'Lupakan' : 'Forget';
  String get connected => isId ? 'Terhubung' : 'Connected';
  String get connecting => isId ? 'Menghubungkan…' : 'Connecting…';
  String get awaitingAuth => isId ? 'Menunggu izin TV' : 'Awaiting TV approval';
  String get disconnected => isId ? 'Terputus' : 'Disconnected';
  String get onboardingAdb => isId ? 'Panduan ADB TV' : 'TV ADB guide';

  // Pairing & Auth
  String get pinTitle => isId ? 'Masukkan PIN dari layar TV' : 'Enter PIN shown on TV';
  String get pinSubtitle => isId
      ? '6 karakter heksadesimal (0–9, A–F)'
      : '6 hexadecimal characters (0–9, A–F)';
  String get pinMismatch =>
      isId ? 'PIN tidak cocok. Periksa layar TV.' : 'PIN mismatch. Check the TV screen.';
  String get adbAuthTitle => isId ? 'Izinkan debugging di TV' : 'Allow debugging on TV';
  String get adbAuthBody => isId
      ? 'Pilih "Selalu izinkan dari komputer ini" lalu tekan OK pada dialog yang muncul di layar Android TV.'
      : 'Select "Always allow from this computer" and press OK on the prompt shown on your TV.';
  String get retry => isId ? 'Coba lagi' : 'Retry';
  String get cancel => isId ? 'Batal' : 'Cancel';
  String get save => isId ? 'Simpan' : 'Save';
  String get send => isId ? 'Kirim' : 'Send';

  // Remote
  String get noActiveTv => isId ? 'Pilih atau tambahkan TV dulu' : 'Select or add a TV first';
  String get sendTextHint => isId ? 'Ketik teks ke TV…' : 'Type text to TV…';
  String get liveTyping => isId ? 'Ketik langsung' : 'Live typing';
  String get touchpadMode => isId ? 'Touchpad' : 'Touchpad';
  String get numpad => isId ? 'Numpad' : 'Numpad';
  String get favoriteApps => isId ? 'App favorit' : 'Favorite apps';
  String get showMirror => isId ? 'Tampilkan mirror' : 'Show mirror';
  String get hideMirror => isId ? 'Sembunyikan mirror' : 'Hide mirror';

  // Mirror
  String get startMirror => isId ? 'Mulai Mirror (scrcpy)' : 'Start Mirror (scrcpy)';
  String get stopMirror => isId ? 'Hentikan Mirror' : 'Stop Mirror';
  String get mirrorNeedsAdb => isId
      ? 'Mirror layar memakai scrcpy lewat ADB over Wi-Fi. Aktifkan koneksi ADB terlebih dahulu.'
      : 'Screen mirroring uses scrcpy over ADB over Wi-Fi. Connect ADB first.';
  String get qualitySaver => isId ? 'Hemat' : 'Saver';
  String get qualityBalanced => isId ? 'Seimbang' : 'Balanced';
  String get qualitySharp => isId ? 'Tajam' : 'Sharp';
  String get tvScreenOff => isId ? 'Matikan layar TV' : 'Turn TV screen off';
  String get tvScreenOn => isId ? 'Nyalakan layar TV' : 'Turn TV screen on';

  // Tools & Settings
  String get toolsTitle => isId ? 'Alat ADB' : 'ADB Tools';
  String get settingsTitle => isId ? 'Setelan' : 'Settings';
  String get takeScreenshot => isId ? 'Ambil Screenshot' : 'Capture Screenshot';
  String get installApk => isId ? 'Install APK ke TV' : 'Install APK to TV';
  String get disableAdbWifi => isId ? 'Matikan ADB TCP' : 'Disable ADB TCP';
  String get shellHint => isId ? 'Perintah shell ADB…' : 'ADB shell command…';
}
