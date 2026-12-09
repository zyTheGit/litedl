import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';

/// 按行解析批量视频链接：去除空白行、过滤非 http/https 链接并保持顺序去重。
List<String> parseBatchVideoUrls(String rawText) {
  final seen = <String>{};
  final result = <String>[];
  for (final line in const LineSplitter().convert(rawText)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) continue;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') continue;
    if (seen.add(trimmed)) {
      result.add(trimmed);
    }
  }
  return result;
}

/// 弹出多行链接批量导入面板，返回本次成功导入的任务数（取消则返回 null）。
Future<int?> showBatchImportSheet(
  BuildContext context, {
  required TargetFormat defaultFormat,
  required Future<int> Function(List<String> urls, TargetFormat format) onImport,
}) {
  final colors = context.appColors;
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: colors.scrim,
    isScrollControlled: true,
    builder: (sheetCtx) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(sheetCtx).size.height * 0.88,
      ),
      child: _BatchImportSheet(
        defaultFormat: defaultFormat,
        onImport: onImport,
      ),
    ),
  );
}

class _BatchImportSheet extends StatefulWidget {
  const _BatchImportSheet({
    required this.defaultFormat,
    required this.onImport,
  });

  final TargetFormat defaultFormat;
  final Future<int> Function(List<String> urls, TargetFormat format) onImport;

  @override
  State<_BatchImportSheet> createState() => _BatchImportSheetState();
}

class _BatchImportSheetState extends State<_BatchImportSheet> {
  final _textController = TextEditingController();
  late TargetFormat _format = widget.defaultFormat;
  List<String> _parsedUrls = const [];
  bool _submitting = false;
  int? _importedCount;

  @override
  void initState() {
    super.initState();
    _textController.addListener(_handleTextChanged);
  }

  @override
  void dispose() {
    _textController
      ..removeListener(_handleTextChanged)
      ..dispose();
    super.dispose();
  }

  void _handleTextChanged() {
    final next = parseBatchVideoUrls(_textController.text);
    setState(() {
      _parsedUrls = next;
      if (_importedCount != null) {
        _importedCount = null;
      }
    });
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted || text.isEmpty) return;
    final current = _textController.text.trim();
    _textController.text = current.isEmpty ? text : '$current\n$text';
    _textController.selection = TextSelection.collapsed(
      offset: _textController.text.length,
    );
  }

  Future<void> _submit() async {
    if (_submitting || _parsedUrls.isEmpty) return;
    setState(() => _submitting = true);
    try {
      final count = await widget.onImport(_parsedUrls, _format);
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _importedCount = count;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: colors.borderHairline)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(
              onClose: () => Navigator.of(context).pop(_importedCount),
            ),
            const SizedBox(height: 12),
            _UrlInputBox(
              controller: _textController,
              parsedCount: _parsedUrls.length,
              onPaste: _pasteFromClipboard,
            ),
            const SizedBox(height: 14),
            Text(
              '输出格式',
              style: AppTypography.metaMedium.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: 8),
            SegmentedControl<TargetFormat>(
              value: _format,
              options: const [
                SegmentOption(value: TargetFormat.mp4, label: 'MP4'),
                SegmentOption(value: TargetFormat.mkv, label: 'MKV'),
                SegmentOption(value: TargetFormat.ts, label: 'TS'),
              ],
              onChanged: (value) => setState(() => _format = value),
            ),
            if (_importedCount != null) ...[
              const SizedBox(height: 12),
              _ImportResultBanner(count: _importedCount!),
            ],
            const SizedBox(height: 16),
            _SheetFooter(
              canSubmit: _parsedUrls.isNotEmpty && !_submitting,
              submitting: _submitting,
              importedCount: _importedCount,
              onSubmit: _submit,
              onDone: () => Navigator.of(context).pop(_importedCount),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      children: [
        Expanded(
          child: Text(
            '批量导入链接',
            style: AppTypography.title.copyWith(color: colors.textPrimary),
          ),
        ),
        IconButton(
          key: const Key('batchImportCloseBtn'),
          onPressed: onClose,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: AppIcon(AppIconKind.close, size: 18, color: colors.textMuted),
        ),
      ],
    );
  }
}

class _UrlInputBox extends StatelessWidget {
  const _UrlInputBox({
    required this.controller,
    required this.parsedCount,
    required this.onPaste,
  });

  final TextEditingController controller;
  final int parsedCount;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('batchImportUrlInput'),
          controller: controller,
          minLines: 4,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          style: AppTypography.body.copyWith(color: colors.textPrimary),
          decoration: InputDecoration(
            hintText: '每行粘贴一个 http/https 视频链接',
            hintStyle: AppTypography.body.copyWith(color: colors.textMuted),
            filled: true,
            fillColor: colors.bgSecondary,
            contentPadding: const EdgeInsets.all(12),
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
              borderSide: BorderSide(color: colors.accent),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                '已识别 $parsedCount 条有效链接',
                key: const Key('batchImportCountText'),
                style: AppTypography.tabular(
                  AppTypography.metaMedium.copyWith(color: colors.textMuted),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 44,
              child: OutlinedButton(
                key: const Key('batchImportPasteBtn'),
                onPressed: onPaste,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: colors.borderHairline),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  '粘贴剪贴板',
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.metaSemiBold.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ImportResultBanner extends StatelessWidget {
  const _ImportResultBanner({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      key: const Key('batchImportResultBanner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.accent.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          AppIcon(AppIconKind.check, size: 16, color: colors.statusCompleted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '成功加入 $count 个任务到下载队列',
              style: AppTypography.tabular(
                AppTypography.metaSemiBold.copyWith(color: colors.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetFooter extends StatelessWidget {
  const _SheetFooter({
    required this.canSubmit,
    required this.submitting,
    required this.importedCount,
    required this.onSubmit,
    required this.onDone,
  });

  final bool canSubmit;
  final bool submitting;
  final int? importedCount;
  final VoidCallback onSubmit;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    if (importedCount != null) {
      return SizedBox(
        height: 46,
        child: FilledButton(
          key: const Key('batchImportDoneBtn'),
          onPressed: onDone,
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('完成', maxLines: 1, softWrap: false),
        ),
      );
    }

    return SizedBox(
      height: 46,
      child: FilledButton(
        key: const Key('batchImportSubmitBtn'),
        onPressed: canSubmit ? onSubmit : null,
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: colors.onAccent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Text(
          submitting ? '正在加入队列...' : '全部加入队列',
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}
