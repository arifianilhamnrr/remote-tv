import 'package:flutter/foundation.dart';

/// Represents an application on Android TV launchable via ATV link or ADB.
@immutable
final class TvAppInfo {
  const TvAppInfo({
    required this.packageName,
    required this.label,
    this.appLink,
    this.isFavorite = false,
  });

  final String packageName;
  final String label;
  final String? appLink;
  final bool isFavorite;

  TvAppInfo copyWith({bool? isFavorite, String? label, String? appLink}) {
    return TvAppInfo(
      packageName: packageName,
      label: label ?? this.label,
      appLink: appLink ?? this.appLink,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  Map<String, Object?> toJson() => {
        'packageName': packageName,
        'label': label,
        'appLink': appLink,
        'isFavorite': isFavorite,
      };

  factory TvAppInfo.fromJson(Map<String, Object?> json) => TvAppInfo(
        packageName: json['packageName'] as String,
        label: json['label'] as String,
        appLink: json['appLink'] as String?,
        isFavorite: json['isFavorite'] as bool? ?? false,
      );

  static const List<TvAppInfo> defaultFavorites = [
    TvAppInfo(
      packageName: 'com.google.android.youtube.tv',
      label: 'YouTube',
      appLink: 'https://www.youtube.com',
      isFavorite: true,
    ),
    TvAppInfo(
      packageName: 'com.netflix.ninja',
      label: 'Netflix',
      appLink: 'https://www.netflix.com',
      isFavorite: true,
    ),
    TvAppInfo(
      packageName: 'com.amazon.amazonvideo.livingroom',
      label: 'Prime Video',
      appLink: 'https://app.primevideo.com',
      isFavorite: true,
    ),
    TvAppInfo(
      packageName: 'com.spotify.tv.android',
      label: 'Spotify',
      appLink: 'spotify:',
      isFavorite: true,
    ),
    TvAppInfo(
      packageName: 'com.plexapp.android',
      label: 'Plex',
      appLink: 'plex:',
      isFavorite: false,
    ),
    TvAppInfo(
      packageName: 'com.disney.disneyplus',
      label: 'Disney+',
      appLink: 'https://www.disneyplus.com',
      isFavorite: false,
    ),
  ];
}
