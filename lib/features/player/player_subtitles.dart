import 'package:flutter/material.dart';
import 'package:litedl/core/gateway/text_document_gateway.dart';
import 'package:litedl/core/models/subtitle_track_option.dart';
import 'package:litedl/features/player/subtitle_document.dart';
import 'package:litedl/shared/theme/app_theme.dart';

class PlayerSubtitleController extends ChangeNotifier {
  PlayerSubtitleController({
    required this.tracks,
    required this.headers,
  });

  final List<SubtitleTrackOption> tracks;
  final Map<String, String> headers;
  List<SubtitleCue> _cues = const [];
  String _label = '关闭';
  String? _error;
  bool _loading = false;
  int _generation = 0;

  String get label => _label;
  String? get error => _error;
  bool get loading => _loading;

  SubtitleCue? cueAt(Duration position) {
    var low = 0;
    var high = _cues.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_cues[middle].start <= position) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low == 0) return null;
    final candidate = _cues[low - 1];
    return position <= candidate.end ? candidate : null;
  }

  Future<void> selectTrack(SubtitleTrackOption track) async {
    final generation = ++_generation;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final cues = await loadSubtitleTrack(track.url, headers: headers);
      if (generation != _generation) return;
      _cues = cues;
      _label = track.label;
    } on Object catch (error) {
      if (generation != _generation) return;
      _cues = const [];
      _error = '字幕加载失败：$error';
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> mountFile() async {
    final document = await openTextDocument();
    if (document == null) return;
    final generation = ++_generation;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final cues = parseSubtitleDocument(document['content']!);
      if (generation != _generation) return;
      if (cues.isEmpty) throw const FormatException('未找到有效字幕时间轴');
      _cues = cues;
      _label = document['name']!.isEmpty ? '外置字幕' : document['name']!;
    } on Object catch (error) {
      if (generation != _generation) return;
      _error = '字幕文件无法读取：$error';
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  void disable() {
    _generation++;
    _cues = const [];
    _label = '关闭';
    _error = null;
    notifyListeners();
  }

  Future<void> export({required bool asSrt}) async {
    if (_cues.isEmpty) return;
    final name = 'LiteDL-subtitle.${asSrt ? 'srt' : 'vtt'}';
    await saveTextDocument(
      fileName: name,
      content: asSrt ? subtitlesAsSrt(_cues) : subtitlesAsVtt(_cues),
    );
  }
}

Future<void> showPlayerSubtitleMenu(
  BuildContext context,
  PlayerSubtitleController controller,
) async {
  final colors = context.appColors;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgSurface,
    isScrollControlled: true,
    builder: (_) => SafeArea(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('字幕 · ${controller.label}',
                  style: AppTypography.title.copyWith(color: colors.textPrimary)),
              if (controller.loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              if (controller.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(controller.error!,
                      style: AppTypography.meta.copyWith(color: colors.statusError)),
                ),
              const SizedBox(height: 8),
              _SubtitleAction(
                label: '关闭字幕',
                onPressed: () async => controller.disable(),
              ),
              for (final track in controller.tracks)
                _SubtitleAction(
                  label: track.isDefault ? '${track.label} · 默认' : track.label,
                  onPressed: () => controller.selectTrack(track),
                ),
              _SubtitleAction(label: '挂载 .srt / .vtt 文件', onPressed: controller.mountFile),
              if (controller.label != '关闭') ...[
                const Divider(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _SubtitleAction(
                        label: '导出 .srt',
                        onPressed: () => controller.export(asSrt: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SubtitleAction(
                        label: '导出 .vtt',
                        onPressed: () => controller.export(asSrt: false),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _SubtitleAction extends StatelessWidget {
  const _SubtitleAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(alignment: Alignment.centerLeft),
          child: Text(label, maxLines: 1, softWrap: false),
        ),
      );
}

class SubtitleCaption extends StatelessWidget {
  const SubtitleCaption({super.key, required this.cue});

  final SubtitleCue? cue;

  @override
  Widget build(BuildContext context) {
    if (cue == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0, 0.64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text(
                cue!.text,
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium.copyWith(
                  color: Colors.white,
                  shadows: const [Shadow(blurRadius: 2, color: Colors.black)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
