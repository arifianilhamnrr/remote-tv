/// Canonical Android TV keycodes matching `android/keycodes.h` and `remotemessage.proto`.
enum RemoteKey {
  dpadUp(19, 'Atas', 'Up'),
  dpadDown(20, 'Bawah', 'Down'),
  dpadLeft(21, 'Kiri', 'Left'),
  dpadRight(22, 'Kanan', 'Right'),
  dpadCenter(23, 'OK', 'OK'),
  back(4, 'Kembali', 'Back'),
  home(3, 'Beranda', 'Home'),
  menu(82, 'Menu', 'Menu'),
  recentApps(187, 'Terbaru', 'Recents'),
  volumeUp(24, 'Volume +', 'Vol +'),
  volumeDown(25, 'Volume −', 'Vol −'),
  volumeMute(164, 'Bisu', 'Mute'),
  power(26, 'Daya', 'Power'),
  playPause(85, 'Putar / Jeda', 'Play / Pause'),
  mediaStop(86, 'Stop', 'Stop'),
  mediaNext(87, 'Berikutnya', 'Next'),
  mediaPrev(88, 'Sebelumnya', 'Previous'),
  rewind(89, 'Mundur', 'Rewind'),
  fastForward(90, 'Maju', 'Fast Forward'),
  channelUp(166, 'Saluran +', 'CH +'),
  channelDown(167, 'Saluran −', 'CH −'),
  inputSource(178, 'Sumber', 'Input'),
  settings(176, 'Setelan', 'Settings'),
  search(84, 'Cari', 'Search'),
  del(67, 'Hapus', 'Backspace'),
  enter(66, 'Enter', 'Enter'),
  space(62, 'Spasi', 'Space'),
  num0(7, '0', '0'),
  num1(8, '1', '1'),
  num2(9, '2', '2'),
  num3(10, '3', '3'),
  num4(11, '4', '4'),
  num5(12, '5', '5'),
  num6(13, '6', '6'),
  num7(14, '7', '7'),
  num8(15, '8', '8'),
  num9(16, '9', '9');

  const RemoteKey(this.androidKeyCode, this.labelId, this.labelEn);

  final int androidKeyCode;
  final String labelId;
  final String labelEn;
}
