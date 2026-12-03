import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:scrcpy_client/scrcpy_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/tv_app_info.dart';
import '../../domain/models/tv_device.dart';

/// Persisted user preferences for mirror quality, theme, glass tier, and l10n.
@immutable
final class AppSettings {
  const AppSettings({
    this.preset = ScrcpyQualityPreset.balanced,
    this.maxSize = 1280,
    this.videoBitRate = 8000000,
    this.maxFps = 60,
    this.glassTier = GlassRenderTier.auto,
    this.themeMode = ThemeMode.dark,
    this.localeCode = 'id',
    this.autoReconnect = true,
    this.sensorHighlight = false,
    this.hapticFeedback = true,
    this.lastDeviceId,
  });

  final ScrcpyQualityPreset preset;
  final int maxSize;
  final int videoBitRate;
  final int maxFps;
  final GlassRenderTier glassTier;
  final ThemeMode themeMode;
  final String localeCode;
  final bool autoReconnect;
  final bool sensorHighlight;
  final bool hapticFeedback;
  final String? lastDeviceId;

  AppSettings copyWith({
    ScrcpyQualityPreset? preset,
    int? maxSize,
    int? videoBitRate,
    int? maxFps,
    GlassRenderTier? glassTier,
    ThemeMode? themeMode,
    String? localeCode,
    bool? autoReconnect,
    bool? sensorHighlight,
    bool? hapticFeedback,
    String? lastDeviceId,
  }) {
    return AppSettings(
      preset: preset ?? this.preset,
      maxSize: maxSize ?? this.maxSize,
      videoBitRate: videoBitRate ?? this.videoBitRate,
      maxFps: maxFps ?? this.maxFps,
      glassTier: glassTier ?? this.glassTier,
      themeMode: themeMode ?? this.themeMode,
      localeCode: localeCode ?? this.localeCode,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      sensorHighlight: sensorHighlight ?? this.sensorHighlight,
      hapticFeedback: hapticFeedback ?? this.hapticFeedback,
      lastDeviceId: lastDeviceId ?? this.lastDeviceId,
    );
  }

  Map<String, Object?> toJson() => {
        'preset': preset.name,
        'maxSize': maxSize,
        'videoBitRate': videoBitRate,
        'maxFps': maxFps,
        'glassTier': glassTier.name,
        'themeMode': themeMode.name,
        'localeCode': localeCode,
        'autoReconnect': autoReconnect,
        'sensorHighlight': sensorHighlight,
        'hapticFeedback': hapticFeedback,
        'lastDeviceId': lastDeviceId,
      };

  factory AppSettings.fromJson(Map<String, Object?> json) {
    final presetName = json['preset'] as String?;
    final tierName = json['glassTier'] as String?;
    final themeName = json['themeMode'] as String?;
    return AppSettings(
      preset: ScrcpyQualityPreset.values.firstWhere(
        (e) => e.name == presetName,
        orElse: () => ScrcpyQualityPreset.balanced,
      ),
      maxSize: (json['maxSize'] as num?)?.toInt() ?? 1280,
      videoBitRate: (json['videoBitRate'] as num?)?.toInt() ?? 8000000,
      maxFps: (json['maxFps'] as num?)?.toInt() ?? 60,
      glassTier: GlassRenderTier.values.firstWhere(
        (e) => e.name == tierName,
        orElse: () => GlassRenderTier.auto,
      ),
      themeMode: ThemeMode.values.firstWhere(
        (e) => e.name == themeName,
        orElse: () => ThemeMode.dark,
      ),
      localeCode: json['localeCode'] as String? ?? 'id',
      autoReconnect: json['autoReconnect'] as bool? ?? true,
      sensorHighlight: json['sensorHighlight'] as bool? ?? false,
      hapticFeedback: json['hapticFeedback'] as bool? ?? true,
      lastDeviceId: json['lastDeviceId'] as String?,
    );
  }
}

/// Persists saved TV devices, favorite apps, and user preferences.
final class DeviceRepository {
  static const _devicesKey = 'remote_tv.devices.v1';
  static const _appsKey = 'remote_tv.favorite_apps.v1';
  static const _settingsKey = 'remote_tv.settings.v1';

  Future<List<TvDevice>> loadDevices() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_devicesKey);
    if (raw == null || raw.isEmpty) return const [];
    final list = jsonDecode(raw) as List<Object?>;
    return list
        .whereType<Map<String, Object?>>()
        .map(TvDevice.fromJson)
        .toList();
  }

  Future<void> saveDevices(List<TvDevice> devices) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _devicesKey,
      jsonEncode(devices.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<TvAppInfo>> loadFavoriteApps() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_appsKey);
    if (raw == null || raw.isEmpty) return TvAppInfo.defaultFavorites;
    final list = jsonDecode(raw) as List<Object?>;
    final apps = list
        .whereType<Map<String, Object?>>()
        .map(TvAppInfo.fromJson)
        .toList();
    return apps.isEmpty ? TvAppInfo.defaultFavorites : apps;
  }

  Future<void> saveFavoriteApps(List<TvAppInfo> apps) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _appsKey,
      jsonEncode(apps.map((e) => e.toJson()).toList()),
    );
  }

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    return AppSettings.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }
}
