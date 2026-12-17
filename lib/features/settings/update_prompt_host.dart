import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/features/settings/update_controller.dart';
import 'package:litedl/features/settings/update_dialog.dart';

/// 更新提醒宿主：挂在 `MaterialApp.builder` 中监听控制器与 App 生命周期。
///
/// 冷启动 / 回到前台触发轮询；控制器发出弹窗请求时（发现新版本）在根导航器上弹出升级弹窗。
class UpdatePromptHost extends StatefulWidget {
  const UpdatePromptHost({
    super.key,
    required this.controller,
    required this.navigatorKey,
    required this.child,
  });

  final UpdateController controller;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<UpdatePromptHost> createState() => _UpdatePromptHostState();
}

class _UpdatePromptHostState extends State<UpdatePromptHost>
    with WidgetsBindingObserver {
  int _lastDialogSeq = 0;
  bool _showingDialog = false;

  @override
  void initState() {
    super.initState();
    _lastDialogSeq = widget.controller.dialogRequestSeq;
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.controller.handleAppResumed());
      _onControllerChanged();
    });
  }

  @override
  void didUpdateWidget(covariant UpdatePromptHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _lastDialogSeq = widget.controller.dialogRequestSeq;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.controller.handleAppResumed());
    }
  }

  void _onControllerChanged() {
    if (_showingDialog || !mounted) return;
    if (widget.controller.dialogRequestSeq == _lastDialogSeq) return;
    _lastDialogSeq = widget.controller.dialogRequestSeq;
    if (widget.controller.phase != UpdatePhase.available) return;
    unawaited(_openDialog());
  }

  Future<void> _openDialog() async {
    final context = widget.navigatorKey.currentState?.overlay?.context;
    if (context == null) return;
    _showingDialog = true;
    try {
      await showUpdateDialog(context, widget.controller);
    } finally {
      _showingDialog = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
