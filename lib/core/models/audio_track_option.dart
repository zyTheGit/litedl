import 'package:flutter/foundation.dart';

/// HLS Master Playlist 中的独立音频轨描述（对应 `#EXT-X-MEDIA:TYPE=AUDIO`）。
@immutable
class AudioTrackOption {
  const AudioTrackOption({
    required this.groupId,
    required this.url,
    required this.name,
    this.language = '',
    this.isDefault = false,
    this.autoSelect = false,
    this.channels = '',
    this.codecs = '',
  });

  final String groupId;
  final String url;
  final String name;
  final String language;
  final bool isDefault;
  final bool autoSelect;
  final String channels;
  final String codecs;

  String get displayLabel {
    final cleanName = name.trim();
    final cleanLang = language.trim();
    if (cleanName.isNotEmpty &&
        cleanLang.isNotEmpty &&
        cleanName.toLowerCase() != cleanLang.toLowerCase()) {
      return '$cleanName · $cleanLang';
    }
    if (cleanName.isNotEmpty) return cleanName;
    if (cleanLang.isNotEmpty) return cleanLang;
    return '默认音轨';
  }

  factory AudioTrackOption.fromMap(Map<String, dynamic> map) {
    return AudioTrackOption(
      groupId: map['groupId'] as String? ?? '',
      url: map['url'] as String? ?? '',
      name: map['name'] as String? ?? '',
      language: map['language'] as String? ?? '',
      isDefault: map['isDefault'] as bool? ?? false,
      autoSelect: map['autoSelect'] as bool? ?? false,
      channels: map['channels'] as String? ?? '',
      codecs: map['codecs'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'groupId': groupId,
        'url': url,
        'name': name,
        'language': language,
        'isDefault': isDefault,
        'autoSelect': autoSelect,
        'channels': channels,
        'codecs': codecs,
        'displayLabel': displayLabel,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioTrackOption &&
          groupId == other.groupId &&
          url == other.url &&
          name == other.name &&
          language == other.language &&
          isDefault == other.isDefault &&
          autoSelect == other.autoSelect &&
          channels == other.channels &&
          codecs == other.codecs;

  @override
  int get hashCode => Object.hash(
        groupId,
        url,
        name,
        language,
        isDefault,
        autoSelect,
        channels,
        codecs,
      );
}

AudioTrackOption? selectDefaultAudioTrack(List<AudioTrackOption> tracks) {
  final valid = tracks.where((t) => t.url.trim().isNotEmpty).toList();
  if (valid.isEmpty) return null;
  for (final t in valid) {
    if (t.isDefault) return t;
  }
  for (final t in valid) {
    if (t.autoSelect) return t;
  }
  return valid.first;
}
