import 'package:flutter/foundation.dart';

@immutable
class SubtitleTrackOption {
  const SubtitleTrackOption({
    required this.name,
    required this.language,
    required this.url,
    this.groupId = '',
    this.isDefault = false,
    this.autoSelect = false,
  });

  final String name;
  final String language;
  final String url;
  final String groupId;
  final bool isDefault;
  final bool autoSelect;

  String get label {
    if (name.isEmpty) return language.isEmpty ? '字幕' : language;
    if (language.isEmpty || name.toLowerCase() == language.toLowerCase()) {
      return name;
    }
    return '$name · $language';
  }

  factory SubtitleTrackOption.fromMap(Map<String, dynamic> map) =>
      SubtitleTrackOption(
        name: map['name'] as String? ?? '',
        language: map['language'] as String? ?? '',
        url: map['url'] as String? ?? '',
        groupId: map['groupId'] as String? ?? '',
        isDefault: map['isDefault'] as bool? ?? false,
        autoSelect: map['autoSelect'] as bool? ?? false,
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'language': language,
        'url': url,
        'groupId': groupId,
        'isDefault': isDefault,
        'autoSelect': autoSelect,
      };
}
