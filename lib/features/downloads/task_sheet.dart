import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/audio_track_selector.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/storage_preflight.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';

Future<void> showCreateTaskSheet(
  BuildContext context,
  DownloadsController controller, {
  String? initialUrl,
  Map<String, String> initialHeaders = const {},
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: context.appColors.scrim,
    builder: (ctx) => TaskSheet(
      controller: controller,
      initialUrl: initialUrl,
      initialHeaders: initialHeaders,
    ),
  );
}

Future<void> showSwitchQualitySheet(
  BuildContext context,
  DownloadsController controller,
  DownloadTask task,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: context.appColors.scrim,
    builder: (ctx) => TaskSheet(
      controller: controller,
      editingTask: task,
    ),
  );
}

class TaskSheet extends StatefulWidget {
  const TaskSheet({
    super.key,
    required this.controller,
    this.editingTask,
    this.initialUrl,
    this.initialHeaders = const {},
  });

  final DownloadsController controller;
  final DownloadTask? editingTask;
  final String? initialUrl;
  final Map<String, String> initialHeaders;

  bool get isSwitchMode => editingTask != null;

  @override
  State<TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends State<TaskSheet> {
  late final TextEditingController _urlController;
  late final TextEditingController _nameController;
  late final TextEditingController _refererController;
  late final TextEditingController _uaController;
  late final TextEditingController _cookieController;

  ProbeResult? _probeResult;
  List<VideoVariant> _variants = const [];
  int _selectedVariantIndex = 0;
  String _selectedVariantUrl = '';
  String _selectedAudioUrl = '';
  SourceType _sourceType = SourceType.m3u8;
  late TargetFormat _targetFormat;
  bool _headersExpanded = false;
  bool _probing = false;
  bool _submitting = false;
  String? _errorMsg;
  String? _clipboardSuggestedUrl;

  @override
  void initState() {
    super.initState();
    final editing = widget.editingTask;
    _urlController = TextEditingController(text: editing?.sourceUrl ?? widget.initialUrl ?? '');
    _nameController = TextEditingController(text: editing?.name ?? '');
    _refererController = TextEditingController(
      text: editing?.headers['Referer'] ?? widget.initialHeaders['Referer'] ?? '',
    );
    _uaController = TextEditingController(
      text: editing?.headers['User-Agent'] ?? widget.initialHeaders['User-Agent'] ?? '',
    );
    _cookieController = TextEditingController(
      text: editing?.headers['Cookie'] ?? widget.initialHeaders['Cookie'] ?? '',
    );

    if (editing != null) {
      _sourceType = editing.sourceType;
      _variants = editing.variants;
      _selectedVariantUrl = editing.selectedVariantUrl;
      _selectedVariantIndex = _indexOfVariant(
        editing.selectedVariantUrl,
        preferredAudioUrl: editing.selectedAudioUrl,
      );
      _targetFormat = editing.targetFormat;
      _selectedAudioUrl = _resolveAudioUrlForVariant(
        _selectedVariant,
        preferredUrl: editing.selectedAudioUrl,
      );
    } else {
      _targetFormat = widget.controller.config.defaultFormat;
      if (_urlController.text.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _probeUrl());
      } else {
        _checkClipboardForVideoUrl();
      }
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _nameController.dispose();
    _refererController.dispose();
    _uaController.dispose();
    _cookieController.dispose();
    super.dispose();
  }

  Future<void> _checkClipboardForVideoUrl() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (mounted && looksLikeVideoUrl(text)) {
        setState(() => _clipboardSuggestedUrl = text);
      }
    } catch (_) {}
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    setState(() {
      _urlController.text = text;
      _clipboardSuggestedUrl = null;
      _errorMsg = null;
    });
    if (looksLikeVideoUrl(text)) {
      await _probeUrl();
    }
  }

  Map<String, String> _collectHeaders() {
    final headers = <String, String>{};
    if (_refererController.text.trim().isNotEmpty) {
      headers['Referer'] = _refererController.text.trim();
    }
    if (_uaController.text.trim().isNotEmpty) {
      headers['User-Agent'] = _uaController.text.trim();
    }
    if (_cookieController.text.trim().isNotEmpty) {
      headers['Cookie'] = _cookieController.text.trim();
    }
    return headers;
  }

  int _indexOfVariant(String url, {String? preferredAudioUrl}) {
    if (_variants.isEmpty) return 0;
    final pref = preferredAudioUrl?.trim() ?? '';
    if (pref.isNotEmpty) {
      for (var i = 0; i < _variants.length; i++) {
        if (_variants[i].url == url &&
            _variants[i].audioTracks.any((t) => t.url == pref)) {
          return i;
        }
      }
    }
    for (var i = 0; i < _variants.length; i++) {
      if (_variants[i].url == url) return i;
    }
    return 0;
  }

  VideoVariant? get _selectedVariant {
    if (_variants.isEmpty) return null;
    if (_selectedVariantIndex >= 0 && _selectedVariantIndex < _variants.length) {
      return _variants[_selectedVariantIndex];
    }
    return _variants.first;
  }

  List<AudioTrackOption> get _availableAudioTracks =>
      _selectedVariant?.audioTracks ?? const [];

  bool get _selectedHasSeparateAudio =>
      _selectedVariant?.effectiveHasSeparateAudio == true;

  String _resolveAudioUrlForVariant(VideoVariant? variant, {String? preferredUrl}) {
    if (variant == null || variant.audioTracks.isEmpty) return '';
    final pref = preferredUrl?.trim() ?? '';
    if (pref.isNotEmpty) {
      for (final track in variant.audioTracks) {
        if (track.url == pref) return track.url;
      }
      final prevTrack = _findAudioTrackByUrl(pref);
      if (prevTrack != null && prevTrack.language.isNotEmpty) {
        for (final track in variant.audioTracks) {
          if (track.language.toLowerCase() == prevTrack.language.toLowerCase()) {
            return track.url;
          }
        }
      }
    }
    return variant.defaultAudioTrack?.url ?? '';
  }

  AudioTrackOption? _findAudioTrackByUrl(String url) {
    for (final v in _variants) {
      for (final t in v.audioTracks) {
        if (t.url == url) return t;
      }
    }
    return null;
  }

  Future<void> _probeUrl() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _errorMsg = '请输入或粘贴视频链接');
      return;
    }
    setState(() {
      _probing = true;
      _errorMsg = null;
    });
    try {
      final result = await widget.controller.probeUrl(url, headers: _collectHeaders());
      if (!mounted) return;
      if (result.isDrm) {
        setState(() {
          _probing = false;
          _errorMsg = '暂不支持 DRM 受保护视频';
        });
        return;
      }
      if (result.isLive) {
        setState(() {
          _probing = false;
          _errorMsg = '检测到直播流，暂不支持无限直播下载';
        });
        return;
      }

      final nextVariantUrl = result.variants.isNotEmpty
          ? result.variants.first.url
          : result.sourceUrl;
      final firstVariant = result.variants.isNotEmpty ? result.variants.first : null;
      final nextAudioUrl = firstVariant?.defaultAudioTrack?.url ?? '';
      final separateAudio = firstVariant?.effectiveHasSeparateAudio == true;

      var nextFormat = _targetFormat;
      if ((result.sourceType != SourceType.m3u8 || separateAudio) &&
          nextFormat == TargetFormat.ts) {
        nextFormat = result.sourceType == SourceType.mkv ? TargetFormat.mkv : TargetFormat.mp4;
      }

      setState(() {
        _probeResult = result;
        _sourceType = result.sourceType;
        _variants = result.variants;
        _selectedVariantIndex = 0;
        _selectedVariantUrl = nextVariantUrl;
        _selectedAudioUrl = nextAudioUrl;
        _targetFormat = nextFormat;
        if (_nameController.text.trim().isEmpty) {
          _nameController.text = result.suggestedName;
        }
        _probing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _probing = false;
        _errorMsg = e is PlatformException ? (e.message ?? e.code) : e.toString();
      });
    }
  }

  Future<void> _submit() async {
    if (widget.isSwitchMode) {
      final task = widget.editingTask!;
      final variantUnchanged =
          _selectedVariantUrl.isEmpty || _selectedVariantUrl == task.selectedVariantUrl;
      final audioUnchanged = _selectedAudioUrl == task.selectedAudioUrl;
      if (variantUnchanged && audioUnchanged) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _submitting = true;
        _errorMsg = null;
      });
      try {
        await widget.controller.switchQuality(
          task.id,
          _selectedVariantUrl,
          selectedAudioUrl: _selectedAudioUrl.isNotEmpty ? _selectedAudioUrl : null,
        );
        if (mounted) Navigator.of(context).pop();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _errorMsg = e.toString();
        });
      }
      return;
    }

    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _errorMsg = '请输入视频链接');
      return;
    }
    if (_probeResult == null) {
      await _probeUrl();
      if (_probeResult == null) return;
    }
    final avail = await widget.controller.getAvailableStorageBytes();
    if (!mounted) return;
    if (!await confirmLowStorageIfNeeded(
      context,
      availableBytes: avail,
      estimatedTaskBytes: _probeResult!.totalBytes,
    )) {
      return;
    }

    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    try {
      final fallbackName = _probeResult?.suggestedName ?? 'LiteDL_Video';
      final name = _nameController.text.trim().isEmpty
          ? fallbackName
          : sanitizeFileName(_nameController.text);
      await widget.controller.createTask(
        sourceUrl: _probeResult?.sourceUrl ?? url,
        selectedVariantUrl: _selectedVariantUrl.isNotEmpty
            ? _selectedVariantUrl
            : (_probeResult?.sourceUrl ?? url),
        name: name,
        targetFormat: _targetFormat,
        headers: _collectHeaders(),
        selectedAudioUrl: _selectedAudioUrl.isNotEmpty ? _selectedAudioUrl : null,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMsg = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: colors.borderHairline)),
      ),
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.86,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TaskSheetHeader(
                title: widget.isSwitchMode ? '切换画质' : '新建下载任务',
                onClose: () => Navigator.of(context).pop(),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!widget.isSwitchMode) ...[
                        _FieldLabel('视频链接 (支持 M3U8 / MP4 / MKV)'),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: _StyledTextField(
                                controller: _urlController,
                                hintText: '粘贴 .m3u8 / .mp4 / .mkv 链接',
                                key: const Key('taskUrlInput'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _SecondaryButton(
                              label: '粘贴',
                              onPressed: _pasteFromClipboard,
                            ),
                            const SizedBox(width: 8),
                            _SecondaryButton(
                              key: const Key('probeUrlBtn'),
                              label: _probing ? '解析中' : '解析',
                              onPressed: _probing ? null : _probeUrl,
                            ),
                          ],
                        ),
                        if (_clipboardSuggestedUrl != null) ...[
                          const SizedBox(height: 8),
                          GestureDetector(
                            onTap: _pasteFromClipboard,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: colors.accentSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '检测到剪贴板视频链接，点击一键填入并解析',
                                style: AppTypography.metaMedium.copyWith(color: colors.accent),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.bgSecondary,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.borderHairline),
                          ),
                          child: Text(
                            '将清理旧画质临时分片并保留任务名称、请求头与输出格式 (${widget.editingTask!.targetFormat.wire})',
                            style: AppTypography.meta.copyWith(color: colors.textMuted),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (_variants.isNotEmpty) ...[
                        _FieldLabel(
                          widget.isSwitchMode
                              ? '选择新画质'
                              : '可选画质与编码 (默认优先 H.265)',
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: colors.bgCanvas,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.borderHairline),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < _variants.length; i++) ...[
                                if (i > 0)
                                  Divider(height: 1, thickness: 1, color: colors.borderHairline),
                                TaskVariantOptionRow(
                                  variant: _variants[i],
                                  selected: i == _selectedVariantIndex,
                                  onTap: () => setState(() {
                                    final nextVariant = _variants[i];
                                    _selectedVariantIndex = i;
                                    _selectedVariantUrl = nextVariant.url;
                                    _selectedAudioUrl = _resolveAudioUrlForVariant(
                                      nextVariant,
                                      preferredUrl: _selectedAudioUrl,
                                    );
                                    if (nextVariant.effectiveHasSeparateAudio &&
                                        _targetFormat == TargetFormat.ts) {
                                      _targetFormat = TargetFormat.mp4;
                                    }
                                  }),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (_availableAudioTracks.length >= 2) ...[
                        AudioTrackSelector(
                          tracks: _availableAudioTracks,
                          selectedUrl: _selectedAudioUrl,
                          onSelect: (url) => setState(() => _selectedAudioUrl = url),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (!widget.isSwitchMode) ...[
                        _FieldLabel('自定义文件名称'),
                        const SizedBox(height: 6),
                        _StyledTextField(
                          key: const Key('taskNameInput'),
                          controller: _nameController,
                          hintText: '默认自动提取片名',
                        ),
                        const SizedBox(height: 16),
                        _FieldLabel('输出格式 (单选输出 1 份文件，无损封装)'),
                        const SizedBox(height: 6),
                        SegmentedControl<TargetFormat>(
                          value: _targetFormat,
                          onChanged: (fmt) => setState(() => _targetFormat = fmt),
                          options: [
                            const SegmentOption(value: TargetFormat.mp4, label: 'MP4（推荐）'),
                            const SegmentOption(value: TargetFormat.mkv, label: 'MKV'),
                            SegmentOption(
                              value: TargetFormat.ts,
                              label: 'TS',
                              enabled: _sourceType == SourceType.m3u8 && !_selectedHasSeparateAudio,
                            ),
                          ],
                        ),
                        if (_sourceType == SourceType.m3u8 && _selectedHasSeparateAudio)
                          const SeparateAudioFormatHint(),
                        const SizedBox(height: 12),
                        InkWell(
                          onTap: () => setState(() => _headersExpanded = !_headersExpanded),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _headersExpanded
                                      ? '高级选项：自定义请求头 (已展开)'
                                      : '高级选项：自定义请求头 (已折叠)',
                                  style: AppTypography.metaSemiBold.copyWith(color: colors.accent),
                                ),
                                AppIcon(
                                  _headersExpanded ? AppIconKind.chevronUp : AppIconKind.chevronDown,
                                  size: 16,
                                  color: colors.accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_headersExpanded) ...[
                          const SizedBox(height: 6),
                          _StyledTextField(
                            controller: _refererController,
                            hintText: 'Referer，例如 https://media.example.org/',
                          ),
                          const SizedBox(height: 8),
                          _StyledTextField(
                            controller: _uaController,
                            hintText: 'User-Agent (默认跟随系统)',
                          ),
                          const SizedBox(height: 8),
                          _StyledTextField(
                            controller: _cookieController,
                            hintText: 'Cookie (可选)',
                          ),
                        ],
                      ],
                      if (_errorMsg != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _errorMsg!,
                          style: AppTypography.metaMedium.copyWith(color: colors.statusError),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.borderHairline)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    key: const Key('confirmTaskSheetBtn'),
                    onPressed: _submitting ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text(
                      _submitting
                          ? '处理中...'
                          : (widget.isSwitchMode ? '确认切换画质' : '开始下载'),
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.bodySemiBold.copyWith(color: colors.onAccent),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Text(
      text,
      style: AppTypography.metaMedium.copyWith(color: colors.textMuted),
    );
  }
}

class _StyledTextField extends StatelessWidget {
  const _StyledTextField({
    super.key,
    required this.controller,
    required this.hintText,
  });

  final TextEditingController controller;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return TextField(
      controller: controller,
      style: AppTypography.body.copyWith(color: colors.textPrimary),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: AppTypography.body.copyWith(color: colors.textMuted),
        filled: true,
        fillColor: colors.bgSecondary,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.borderHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.borderHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.accent, width: 1.4),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          backgroundColor: colors.bgSecondary,
          foregroundColor: colors.textPrimary,
          side: BorderSide(color: colors.borderHairline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: AppTypography.metaSemiBold.copyWith(color: colors.textPrimary),
        ),
      ),
    );
  }
}
