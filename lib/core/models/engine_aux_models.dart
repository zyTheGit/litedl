import 'package:flutter/foundation.dart';
import 'package:litedl/core/models/download_models.dart';

@immutable
class FilterRule {
  const FilterRule({
    required this.id,
    required this.keyword,
    required this.enabled,
  });

  final String id;
  final String keyword;
  final bool enabled;

  FilterRule copyWith({String? keyword, bool? enabled}) => FilterRule(
        id: id,
        keyword: keyword ?? this.keyword,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'keyword': keyword,
        'enabled': enabled,
      };

  factory FilterRule.fromMap(Map<String, dynamic> map) => FilterRule(
        id: map['id'] as String? ?? '',
        keyword: map['keyword'] as String? ?? '',
        enabled: map['enabled'] as bool? ?? true,
      );
}

/// 嗅探列表第一层静默探测结果（对应原生 `probeSniffSummary`）。
@immutable
class SniffSummary {
  const SniffSummary({
    required this.sourceUrl,
    required this.sourceType,
    required this.isLive,
    required this.isDrm,
    required this.durationSec,
    required this.totalBytes,
    required this.supportsRange,
    required this.qualityLabel,
    required this.codecLabel,
    required this.multiVariant,
    required this.isEncrypted,
    this.hasSeparateAudio = false,
  });

  final String sourceUrl;
  final SourceType sourceType;
  final bool isLive;
  final bool isDrm;
  final double durationSec;
  final int totalBytes;
  final bool supportsRange;
  final String qualityLabel;
  final String codecLabel;
  final bool multiVariant;
  final bool isEncrypted;
  final bool hasSeparateAudio;

  factory SniffSummary.fromMap(Map<String, dynamic> map) => SniffSummary(
        sourceUrl: map['sourceUrl'] as String? ?? '',
        sourceType: SourceType.fromWire(map['sourceType'] as String?),
        isLive: map['isLive'] as bool? ?? false,
        isDrm: map['isDrm'] as bool? ?? false,
        durationSec: (map['durationSec'] as num?)?.toDouble() ?? 0.0,
        totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
        supportsRange: map['supportsRange'] as bool? ?? false,
        qualityLabel: map['qualityLabel'] as String? ?? '',
        codecLabel: map['codecLabel'] as String? ?? 'UNKNOWN',
        multiVariant: map['multiVariant'] as bool? ?? false,
        isEncrypted: map['isEncrypted'] as bool? ?? false,
        hasSeparateAudio: map['hasSeparateAudio'] as bool? ?? false,
      );
}

@immutable
class SystemStatus {
  const SystemStatus({
    required this.notificationsGranted,
    required this.batteryOptimizationIgnored,
    required this.isWifiConnected,
  });

  final bool notificationsGranted;
  final bool batteryOptimizationIgnored;
  final bool isWifiConnected;

  factory SystemStatus.fromMap(Map<String, dynamic> map) => SystemStatus(
        notificationsGranted: map['notificationsGranted'] as bool? ?? true,
        batteryOptimizationIgnored: map['batteryOptimizationIgnored'] as bool? ?? false,
        isWifiConnected: map['isWifiConnected'] as bool? ?? true,
      );
}
