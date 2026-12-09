import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/screen_orientation_helper.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 应用锁门禁：开启后冷启动与从后台返回都需通过系统验证才显示内容。
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.controller,
    required this.child,
    this.portraitWaitTimeout = const Duration(milliseconds: 350),
  });

  final DownloadsController controller;
  final Widget child;
  final Duration portraitWaitTimeout;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate>
    with WidgetsBindingObserver {
  late bool _locked = widget.controller.appLockEnabled;
  late bool _pendingAutoUnlock = _locked;
  bool _authenticating = false;
  Completer<void>? _portraitWaiter;
  Timer? _portraitTimeoutTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
    if (_locked) {
      unawaited(ScreenOrientationHelper.enterLockPortraitOverride());
    }
    if (_locked && _pendingAutoUnlock) {
      _pendingAutoUnlock = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
    }
  }

  @override
  void dispose() {
    _cancelPortraitWait();
    if (_locked) {
      unawaited(ScreenOrientationHelper.exitLockPortraitOverride());
    }
    widget.controller.removeListener(_onControllerChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!widget.controller.appLockEnabled && _locked) {
      _cancelPortraitWait();
      setState(() {
        _locked = false;
        _pendingAutoUnlock = false;
      });
      unawaited(ScreenOrientationHelper.exitLockPortraitOverride());
    }
  }

  @override
  void didChangeMetrics() {
    final waiter = _portraitWaiter;
    if (waiter == null || waiter.isCompleted || !mounted) return;
    final view = View.of(context);
    final size = view.physicalSize;
    if (size.height >= size.width) {
      _completePortraitWait();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.controller.appLockEnabled) return;
    if (state == AppLifecycleState.paused) {
      // 系统验证弹窗自身会触发 pause，此时不重复上锁。
      if (!widget.controller.authInFlight && !_locked) {
        setState(() {
          _locked = true;
          _pendingAutoUnlock = true;
        });
        unawaited(ScreenOrientationHelper.enterLockPortraitOverride());
      }
    } else if (state == AppLifecycleState.resumed &&
        _locked &&
        _pendingAutoUnlock) {
      _pendingAutoUnlock = false;
      unawaited(_unlock());
    }
  }

  void _completePortraitWait() {
    _portraitTimeoutTimer?.cancel();
    _portraitTimeoutTimer = null;
    final waiter = _portraitWaiter;
    _portraitWaiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
  }

  void _cancelPortraitWait() => _completePortraitWait();

  Future<void> _waitForPortraitIfNeeded() async {
    if (!ScreenOrientationHelper.hasLandscapeContent || !mounted) return;
    final size = MediaQuery.maybeSizeOf(context);
    if (size == null || size.height >= size.width) return;

    _cancelPortraitWait();
    final waiter = Completer<void>();
    _portraitWaiter = waiter;
    _portraitTimeoutTimer =
        Timer(widget.portraitWaitTimeout, _completePortraitWait);
    await waiter.future;
  }

  Future<void> _unlock() async {
    if (_authenticating || !mounted) return;
    setState(() => _authenticating = true);
    if (ScreenOrientationHelper.hasLandscapeContent) {
      await ScreenOrientationHelper.enterLockPortraitOverride();
      await _waitForPortraitIfNeeded();
    } else {
      unawaited(ScreenOrientationHelper.enterLockPortraitOverride());
    }
    if (!mounted || !_locked) {
      if (mounted) setState(() => _authenticating = false);
      return;
    }
    final ok = await widget.controller.unlockWithAuth();
    if (!mounted) return;
    setState(() {
      _authenticating = false;
      if (ok) _locked = false;
    });
    if (ok) {
      unawaited(ScreenOrientationHelper.exitLockPortraitOverride());
    }
  }

  @override
  Widget build(BuildContext context) {
    // 锁屏以叠层呈现而非替换子树：返回前台解锁后保留原 Tab 与页面状态。
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: _locked,
          child: AbsorbPointer(absorbing: _locked, child: widget.child),
        ),
        if (_locked) Positioned.fill(child: _buildLockScreen(context)),
      ],
    );
  }

  Widget _buildLockScreen(BuildContext context) {
    final colors = context.appColors;
    return Material(
      key: const Key('appLockScreen'),
      color: colors.bgCanvas,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(AppIconKind.lock, size: 40, color: colors.textMuted),
                const SizedBox(height: 16),
                Text(
                  'LiteDL 已锁定',
                  style: AppTypography.bodyMedium
                      .copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  '验证指纹或锁屏密码后继续',
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    key: const Key('appLockUnlockBtn'),
                    onPressed: _authenticating ? null : _unlock,
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      _authenticating ? '验证中…' : '解锁',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.metaSemiBold
                          .copyWith(color: colors.onAccent),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
