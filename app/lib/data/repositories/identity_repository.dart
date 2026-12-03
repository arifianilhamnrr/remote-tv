import 'package:adb_dart/adb_dart.dart';
import 'package:atv_remote/atv_remote.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Generates and caches client cryptographic identities (`adbkey` and ATV TLS
/// client certificate) once per installation in OS secure storage (Keystore /
/// Keychain / libsecret), falling back cleanly to local app storage if a
/// headless Linux environment has no unlocked keyring daemon.
final class IdentityRepository {
  IdentityRepository({FlutterSecureStorage? secureStorage})
      : _secure = secureStorage ?? const FlutterSecureStorage();

  static const _adbKeyName = 'remote_tv.adb_private_pem';
  static const _atvCertName = 'remote_tv.atv_cert_pem';
  static const _atvKeyName = 'remote_tv.atv_key_pem';

  final FlutterSecureStorage _secure;
  AdbKeyPair? _cachedAdbKey;
  AtvIdentity? _cachedAtvIdentity;

  Future<AdbKeyPair> getOrCreateAdbKeyPair() async {
    if (_cachedAdbKey != null) return _cachedAdbKey!;
    final existingPem = await _readSecret(_adbKeyName);
    if (existingPem != null && existingPem.isNotEmpty) {
      try {
        return _cachedAdbKey = AdbKeyPair.fromPem(existingPem);
      } catch (_) {
        // Regenerate if stored key was corrupted.
      }
    }
    final generated = AdbKeyPair.generate();
    await _writeSecret(_adbKeyName, generated.toPem());
    return _cachedAdbKey = generated;
  }

  Future<AtvIdentity> getOrCreateAtvIdentity() async {
    if (_cachedAtvIdentity != null) return _cachedAtvIdentity!;
    final certPem = await _readSecret(_atvCertName);
    final keyPem = await _readSecret(_atvKeyName);
    if (certPem != null &&
        certPem.isNotEmpty &&
        keyPem != null &&
        keyPem.isNotEmpty) {
      try {
        return _cachedAtvIdentity = AtvIdentity.fromPem(
          certPem: certPem,
          keyPem: keyPem,
        );
      } catch (_) {
        // Regenerate if stored cert/key pair was corrupted.
      }
    }
    final generated = AtvIdentity.generate(commonName: 'remote-tv');
    await _writeSecret(_atvCertName, generated.certPem);
    await _writeSecret(_atvKeyName, generated.keyPem);
    return _cachedAtvIdentity = generated;
  }

  Future<String?> _readSecret(String key) async {
    try {
      final val = await _secure.read(key: key);
      if (val != null) return val;
    } catch (_) {
      // Fall back to SharedPreferences when desktop keyring daemon is absent.
    }
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('fallback.$key');
  }

  Future<void> _writeSecret(String key, String value) async {
    try {
      await _secure.write(key: key, value: value);
      return;
    } catch (_) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('fallback.$key', value);
    }
  }
}
