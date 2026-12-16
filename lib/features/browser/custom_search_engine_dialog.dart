import 'package:flutter/material.dart';
import 'package:litedl/core/gateway/search_engine_icon_gateway.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/features/browser/custom_search_engine_icon_section.dart';
import 'package:litedl/shared/theme/app_theme.dart';

typedef SearchEngineIconPicker = Future<String?> Function();

/// 自定义搜索引擎配置弹框：名称、搜索地址模板与可选上传图标。
///
/// 下拉菜单与默认搜索引擎设置中的「自定义」入口打开本弹框；
/// 未上传图标或本地文件不可用时使用默认 globe 图标兜底。
Future<SearchEngineConfig?> showCustomSearchEngineDialog(
  BuildContext context, {
  required SearchEngineConfig initial,
  SearchEngineIconPicker? pickIcon,
}) {
  return showDialog<SearchEngineConfig>(
    context: context,
    builder: (_) =>
        _CustomSearchEngineDialog(initial: initial, pickIcon: pickIcon),
  );
}

class _CustomSearchEngineDialog extends StatefulWidget {
  const _CustomSearchEngineDialog({required this.initial, this.pickIcon});

  final SearchEngineConfig initial;
  final SearchEngineIconPicker? pickIcon;

  @override
  State<_CustomSearchEngineDialog> createState() =>
      _CustomSearchEngineDialogState();
}

class _CustomSearchEngineDialogState extends State<_CustomSearchEngineDialog> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.initial.customName,
  );
  late final TextEditingController _urlCtrl = TextEditingController(
    text: widget.initial.customTemplate,
  );
  late String _iconPath = widget.initial.customIconPath;
  String? _error;
  String? _iconError;
  bool _pickingIcon = false;

  bool get _isEditing =>
      widget.initial.customTemplate.trim().isNotEmpty ||
      widget.initial.customName.trim().isNotEmpty;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickIcon() async {
    if (_pickingIcon) return;
    setState(() {
      _pickingIcon = true;
      _iconError = null;
    });
    try {
      final picker = widget.pickIcon ?? pickSearchEngineIcon;
      final path = await picker();
      if (!mounted) return;
      if (path != null && path.trim().isNotEmpty) {
        setState(() => _iconPath = path.trim());
      }
    } catch (_) {
      if (mounted) setState(() => _iconError = '选择图片失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _pickingIcon = false);
    }
  }

  void _resetIcon() {
    setState(() {
      _iconPath = '';
      _iconError = null;
    });
  }

  void _submit() {
    final template = _urlCtrl.text.trim();
    if (!SearchEngineConfig.isValidTemplate(template)) {
      setState(() => _error = '请输入有效的 http(s) 搜索地址，可用 {query} 占位');
      return;
    }
    Navigator.of(context).pop(
      widget.initial.copyWith(
        mode: SearchEngineMode.custom,
        customTemplate: template,
        customName: _nameCtrl.text.trim(),
        customIconPath: _iconPath.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AlertDialog(
      key: const Key('customSearchEngineDialog'),
      backgroundColor: colors.bgSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.borderHairline),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      scrollable: true,
      title: Text(
        _isEditing ? '编辑搜索引擎' : '新增搜索引擎',
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.title.copyWith(color: colors.textPrimary),
      ),
      content: _buildContent(colors),
      actions: _buildActions(colors),
    );
  }

  Widget _buildContent(AppColors colors) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel(text: '名称', colors: colors),
        const SizedBox(height: 6),
        _DialogTextField(
          fieldKey: const Key('customEngineNameInput'),
          controller: _nameCtrl,
          hint: '如 搜狗',
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 12),
        _FieldLabel(text: '搜索地址', colors: colors),
        const SizedBox(height: 6),
        _DialogTextField(
          fieldKey: const Key('customEngineUrlInput'),
          controller: _urlCtrl,
          hint: 'https://example.com/search?q={query}',
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(
            _error!,
            key: const Key('customEngineError'),
            style: AppTypography.meta.copyWith(color: colors.statusError),
          ),
        ],
        const SizedBox(height: 14),
        _FieldLabel(text: '图标', colors: colors),
        const SizedBox(height: 8),
        CustomSearchEngineIconSection(
          iconPath: _iconPath,
          picking: _pickingIcon,
          error: _iconError,
          onPick: _pickIcon,
          onReset: _resetIcon,
        ),
      ],
    );
  }

  List<Widget> _buildActions(AppColors colors) {
    return [
      SizedBox(
        height: 44,
        child: OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: OutlinedButton.styleFrom(
            backgroundColor: colors.bgSecondary,
            side: BorderSide(color: colors.borderHairline),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(
            '取消',
            maxLines: 1,
            softWrap: false,
            style: AppTypography.metaSemiBold.copyWith(
              color: colors.textPrimary,
            ),
          ),
        ),
      ),
      SizedBox(
        height: 44,
        child: FilledButton(
          key: const Key('saveCustomEngineBtn'),
          onPressed: _submit,
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(
            '保存',
            maxLines: 1,
            softWrap: false,
            style: AppTypography.metaSemiBold.copyWith(color: colors.onAccent),
          ),
        ),
      ),
    ];
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text, required this.colors});

  final String text;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTypography.metaMedium.copyWith(color: colors.textPrimary),
    );
  }
}

class _DialogTextField extends StatelessWidget {
  const _DialogTextField({
    required this.fieldKey,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.onSubmitted,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return TextField(
      key: fieldKey,
      controller: controller,
      maxLines: 1,
      style: AppTypography.body.copyWith(color: colors.textPrimary),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: AppTypography.meta.copyWith(color: colors.textMuted),
        filled: true,
        fillColor: colors.bgSecondary,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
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
    );
  }
}
