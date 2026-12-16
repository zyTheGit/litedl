import 'dart:async';

/// 跟踪 seek 后的短暂加载反馈，避免底层 `isBuffering` 尚未切换时界面无响应。
class SeekLoadingTracker {
  SeekLoadingTracker({
    required this.isBuffering,
    required this.onChanged,
    this.isActive,
  });

  final bool Function() isBuffering;
  final void Function() onChanged;
  final bool Function()? isActive;

  bool _pending = false;
  Timer? _timer;

  bool isLoading(bool buffering) => _pending || buffering;

  void markSeek() {
    _timer?.cancel();
    if (!_pending) {
      _pending = true;
      onChanged();
    }
    _timer = Timer(const Duration(milliseconds: 900), _onGraceElapsed);
  }

  void _onGraceElapsed() {
    if (isActive != null && !isActive!()) return;
    if (isBuffering()) {
      _timer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
        if (isActive != null && !isActive!()) {
          timer.cancel();
          return;
        }
        if (!isBuffering()) {
          timer.cancel();
          _pending = false;
          onChanged();
        }
      });
      return;
    }
    _pending = false;
    onChanged();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
