import 'package:flutter/foundation.dart';
import 'package:litedl/core/models/audio_track_option.dart';
import 'package:litedl/core/models/engine_aux_models.dart';
import 'package:litedl/core/models/subtitle_track_option.dart';

export 'package:litedl/core/models/audio_track_option.dart';
export 'package:litedl/core/models/engine_aux_models.dart';
export 'package:litedl/core/models/subtitle_track_option.dart';

enum SourceType {
  m3u8('M3U8'),
  mp4('MP4'),
  mkv('MKV');

  const SourceType(this.wire);
  final String wire;

  String get displayLabel => switch (this) {
        SourceType.m3u8 => 'M3U8',
        SourceType.mp4 => 'MP4 直链',
        SourceType.mkv => 'MKV 直链',
      };

  static SourceType fromWire(String? raw) => switch (raw?.toUpperCase()) {
        'MP4' => SourceType.mp4,
        'MKV' => SourceType.mkv,
        _ => SourceType.m3u8,
      };
}

enum TargetFormat {
  mp4('MP4'),
  mkv('MKV'),
  ts('TS');

  const TargetFormat(this.wire);
  final String wire;

  static TargetFormat fromWire(String? raw) => switch (raw?.toUpperCase()) {
        'MKV' => TargetFormat.mkv,
        'TS' => TargetFormat.ts,
        _ => TargetFormat.mp4,
      };
}

enum TaskStatus {
  queued('QUEUED'),
  downloading('DOWNLOADING'),
  paused('PAUSED'),
  merging('MERGING'),
  completed('COMPLETED'),
  failed('FAILED');

  const TaskStatus(this.wire);
  final String wire;

  bool get isCompleted => this == TaskStatus.completed;
  bool get isActiveTab => this != TaskStatus.completed;

  static TaskStatus fromWire(String? raw) => switch (raw?.toUpperCase()) {
        'DOWNLOADING' => TaskStatus.downloading,
        'PAUSED' => TaskStatus.paused,
        'MERGING' => TaskStatus.merging,
        'COMPLETED' => TaskStatus.completed,
        'FAILED' => TaskStatus.failed,
        _ => TaskStatus.queued,
      };
}

@immutable
class VideoVariant {
  const VideoVariant({
    required this.url,
    required this.qualityLabel,
    required this.codecLabel,
    this.bandwidth = 0,
    this.width = 0,
    this.height = 0,
    this.estimatedBytes = 0,
    this.audioGroupId = '',
    this.audioTracks = const [],
    this.subtitleTracks = const [],
    bool? hasSeparateAudio,
  }) : hasSeparateAudio = hasSeparateAudio ?? false;

  final String url;
  final String qualityLabel;
  final String codecLabel;
  final int bandwidth;
  final int width;
  final int height;
  final int estimatedBytes;
  final String audioGroupId;
  final List<AudioTrackOption> audioTracks;
  final List<SubtitleTrackOption> subtitleTracks;
  final bool hasSeparateAudio;

  bool get effectiveHasSeparateAudio => hasSeparateAudio || audioTracks.isNotEmpty;

  AudioTrackOption? get defaultAudioTrack => selectDefaultAudioTrack(audioTracks);

  factory VideoVariant.fromMap(Map<String, dynamic> map) {
    final rawAudioTracks = map['audioTracks'] as List<dynamic>? ?? const [];
    final tracks = rawAudioTracks
        .whereType<Map<Object?, Object?>>()
        .map((e) => AudioTrackOption.fromMap(Map<String, dynamic>.from(e)))
        .where((t) => t.url.trim().isNotEmpty)
        .toList();
    final rawSubtitleTracks = map['subtitleTracks'] as List<dynamic>? ?? const [];
    final subtitleTracks = rawSubtitleTracks
        .whereType<Map<Object?, Object?>>()
        .map((e) => SubtitleTrackOption.fromMap(Map<String, dynamic>.from(e)))
        .where((track) => track.url.trim().isNotEmpty)
        .toList();
    return VideoVariant(
      url: map['url'] as String? ?? '',
      qualityLabel: map['qualityLabel'] as String? ?? '默认画质',
      codecLabel: map['codecLabel'] as String? ?? 'UNKNOWN',
      bandwidth: (map['bandwidth'] as num?)?.toInt() ?? 0,
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      estimatedBytes: (map['estimatedBytes'] as num?)?.toInt() ?? 0,
      audioGroupId: map['audioGroupId'] as String? ?? '',
      audioTracks: tracks,
      subtitleTracks: subtitleTracks,
      hasSeparateAudio: map['hasSeparateAudio'] as bool? ?? tracks.isNotEmpty,
    );
  }

  Map<String, dynamic> toMap() => {
        'url': url,
        'qualityLabel': qualityLabel,
        'codecLabel': codecLabel,
        'bandwidth': bandwidth,
        'width': width,
        'height': height,
        'estimatedBytes': estimatedBytes,
        'audioGroupId': audioGroupId,
        'audioTracks': audioTracks.map((t) => t.toMap()).toList(),
        'subtitleTracks': subtitleTracks.map((t) => t.toMap()).toList(),
        'hasSeparateAudio': hasSeparateAudio,
      };
}

@immutable
class ProbeResult {
  const ProbeResult({
    required this.sourceUrl,
    required this.sourceType,
    required this.isLive,
    required this.isDrm,
    required this.durationSec,
    required this.totalBytes,
    required this.supportsRange,
    required this.suggestedName,
    required this.isFmp4,
    required this.variants,
  });

  final String sourceUrl;
  final SourceType sourceType;
  final bool isLive;
  final bool isDrm;
  final double durationSec;
  final int totalBytes;
  final bool supportsRange;
  final String suggestedName;
  final bool isFmp4;
  final List<VideoVariant> variants;

  factory ProbeResult.fromMap(Map<String, dynamic> map) {
    final rawVariants = map['variants'] as List<dynamic>? ?? const [];
    return ProbeResult(
      sourceUrl: map['sourceUrl'] as String? ?? '',
      sourceType: SourceType.fromWire(map['sourceType'] as String?),
      isLive: map['isLive'] as bool? ?? false,
      isDrm: map['isDrm'] as bool? ?? false,
      durationSec: (map['durationSec'] as num?)?.toDouble() ?? 0.0,
      totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      supportsRange: map['supportsRange'] as bool? ?? true,
      suggestedName: map['suggestedName'] as String? ?? 'LiteDL_Video',
      isFmp4: map['isFmp4'] as bool? ?? false,
      variants: rawVariants
          .whereType<Map<Object?, Object?>>()
          .map((e) => VideoVariant.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

@immutable
class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.name,
    required this.sourceUrl,
    required this.sourceType,
    required this.selectedVariantUrl,
    required this.qualityLabel,
    required this.codecLabel,
    required this.variants,
    required this.targetFormat,
    required this.headers,
    required this.status,
    required this.queueOrder,
    required this.totalBytes,
    required this.downloadedBytes,
    required this.totalUnits,
    required this.completedUnits,
    required this.progress,
    required this.speedBytesPerSec,
    this.outputPath,
    this.errorMsg,
    this.createdAt = 0,
    this.updatedAt = 0,
    this.selectedAudioUrl = '',
    this.audioLabel = '',
  });

  final String id;
  final String name;
  final String sourceUrl;
  final SourceType sourceType;
  final String selectedVariantUrl;
  final String qualityLabel;
  final String codecLabel;
  final List<VideoVariant> variants;
  final TargetFormat targetFormat;
  final Map<String, String> headers;
  final TaskStatus status;
  final int queueOrder;
  final int totalBytes;
  final int downloadedBytes;
  final int totalUnits;
  final int completedUnits;
  final double progress;
  final int speedBytesPerSec;
  final String? outputPath;
  final String? errorMsg;
  final int createdAt;
  final int updatedAt;
  final String selectedAudioUrl;
  final String audioLabel;

  bool get canSwitchQuality =>
      sourceType == SourceType.m3u8 &&
      (variants.length > 1 || variants.any((v) => v.audioTracks.length > 1)) &&
      !status.isCompleted;

  factory DownloadTask.fromMap(Map<String, dynamic> map) {
    final rawVariants = map['variants'] as List<dynamic>? ?? const [];
    final rawHeaders = map['headers'] as Map<Object?, Object?>? ?? const {};
    return DownloadTask(
      id: map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      sourceUrl: map['sourceUrl'] as String? ?? '',
      sourceType: SourceType.fromWire(map['sourceType'] as String?),
      selectedVariantUrl: map['selectedVariantUrl'] as String? ?? '',
      qualityLabel: map['qualityLabel'] as String? ?? '',
      codecLabel: map['codecLabel'] as String? ?? 'UNKNOWN',
      variants: rawVariants
          .whereType<Map<Object?, Object?>>()
          .map((e) => VideoVariant.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      targetFormat: TargetFormat.fromWire(map['targetFormat'] as String?),
      headers: rawHeaders.map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')),
      status: TaskStatus.fromWire(map['status'] as String?),
      queueOrder: (map['queueOrder'] as num?)?.toInt() ?? 0,
      totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      downloadedBytes: (map['downloadedBytes'] as num?)?.toInt() ?? 0,
      totalUnits: (map['totalUnits'] as num?)?.toInt() ?? 0,
      completedUnits: (map['completedUnits'] as num?)?.toInt() ?? 0,
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      speedBytesPerSec: (map['speedBytesPerSec'] as num?)?.toInt() ?? 0,
      outputPath: map['outputPath'] as String?,
      errorMsg: map['errorMsg'] as String?,
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
      selectedAudioUrl: map['selectedAudioUrl'] as String? ?? '',
      audioLabel: map['audioLabel'] as String? ?? '',
    );
  }

  DownloadTask copyWith({
    String? name,
    TaskStatus? status,
    int? queueOrder,
    String? qualityLabel,
    String? codecLabel,
    String? selectedVariantUrl,
    double? progress,
    int? speedBytesPerSec,
    String? errorMsg,
    String? selectedAudioUrl,
    String? audioLabel,
  }) {
    return DownloadTask(
      id: id,
      name: name ?? this.name,
      sourceUrl: sourceUrl,
      sourceType: sourceType,
      selectedVariantUrl: selectedVariantUrl ?? this.selectedVariantUrl,
      qualityLabel: qualityLabel ?? this.qualityLabel,
      codecLabel: codecLabel ?? this.codecLabel,
      variants: variants,
      targetFormat: targetFormat,
      headers: headers,
      status: status ?? this.status,
      queueOrder: queueOrder ?? this.queueOrder,
      totalBytes: totalBytes,
      downloadedBytes: downloadedBytes,
      totalUnits: totalUnits,
      completedUnits: completedUnits,
      progress: progress ?? this.progress,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      outputPath: outputPath,
      errorMsg: errorMsg ?? this.errorMsg,
      createdAt: createdAt,
      updatedAt: updatedAt,
      selectedAudioUrl: selectedAudioUrl ?? this.selectedAudioUrl,
      audioLabel: audioLabel ?? this.audioLabel,
    );
  }
}

@immutable
class EngineConfig {
  const EngineConfig({
    this.maxThreads = 8,
    this.maxConcurrentTasks = 2,
    this.maxBytesPerSec = 0,
    this.wifiOnly = true,
    this.preferH265 = true,
    this.completionVibration = true,
    this.completionSound = true,
    this.defaultFormat = TargetFormat.mp4,
    this.saveDirUri,
  });

  final int maxThreads;
  final int maxConcurrentTasks;
  final int maxBytesPerSec;
  final bool wifiOnly;
  final bool preferH265;
  final bool completionVibration;
  final bool completionSound;
  final TargetFormat defaultFormat;
  final String? saveDirUri;

  EngineConfig copyWith({
    int? maxThreads,
    int? maxConcurrentTasks,
    int? maxBytesPerSec,
    bool? wifiOnly,
    bool? preferH265,
    bool? completionVibration,
    bool? completionSound,
    TargetFormat? defaultFormat,
    String? saveDirUri,
  }) {
    return EngineConfig(
      maxThreads: (maxThreads ?? this.maxThreads).clamp(1, 32),
      maxConcurrentTasks: (maxConcurrentTasks ?? this.maxConcurrentTasks).clamp(1, 5),
      maxBytesPerSec: (maxBytesPerSec ?? this.maxBytesPerSec).clamp(0, 1024 * 1024 * 1024),
      wifiOnly: wifiOnly ?? this.wifiOnly,
      preferH265: preferH265 ?? this.preferH265,
      completionVibration: completionVibration ?? this.completionVibration,
      completionSound: completionSound ?? this.completionSound,
      defaultFormat: defaultFormat ?? this.defaultFormat,
      saveDirUri: saveDirUri ?? this.saveDirUri,
    );
  }
}

/// 浏览器嗅探到的一条候选资源。
@immutable
class SniffItem {
  const SniffItem({
    required this.id,
    required this.url,
    required this.pageTitle,
    required this.headers,
    required this.probing,
    required this.capturedAt,
    this.pageName = '',
    this.sourceType,
    this.summary,
    this.probeError,
    this.isRecommended = false,
  });

  final String id;
  final String url;

  /// 捕获时的来源页地址。
  final String pageTitle;

  /// 来源页的真实标题（晚于捕获到达，由页面加载完成后回填）。
  final String pageName;

  /// 从 URL 推断的候选来源类型（`M3U8`/`MP4`/`MKV`，可为空待探测）。
  final String? sourceType;

  /// 透传的防盗链请求头（Referer / Cookie / UA）。
  final Map<String, String> headers;

  final SniffSummary? summary;
  final bool probing;
  final String? probeError;
  final int capturedAt;
  final bool isRecommended;

  String get fileName {
    final path = url.split('?').first.split('#').first;
    final seg = path.split('/').where((e) => e.isNotEmpty).toList();
    return _decode(seg.isEmpty ? url : seg.last);
  }

  /// URL 中的中文/空格多以百分号编码出现，解码后才可按关键字搜索与展示。
  static String _decode(String raw) {
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }

  SniffItem copyWith({
    String? pageTitle,
    String? pageName,
    Map<String, String>? headers,
    SniffSummary? summary,
    bool? probing,
    String? probeError,
    bool? isRecommended,
  }) {
    return SniffItem(
      id: id,
      url: url,
      pageTitle: pageTitle ?? this.pageTitle,
      pageName: pageName ?? this.pageName,
      sourceType: sourceType,
      headers: headers ?? this.headers,
      summary: summary ?? this.summary,
      probing: probing ?? this.probing,
      probeError: probeError ?? this.probeError,
      capturedAt: capturedAt,
      isRecommended: isRecommended ?? this.isRecommended,
    );
  }
}
