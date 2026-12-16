import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 底部弹框统一高度系数（与【浏览记录】弹框保持一致）。
const double kAppBottomSheetHeightFactor = 0.86;

/// 底部弹框统一外壳：固定 86% 高度、表面底色、顶部圆角/描边与顶部下滑方块。
class AppBottomSheetShell extends StatelessWidget {
  const AppBottomSheetShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final height =
        MediaQuery.sizeOf(context).height * kAppBottomSheetHeightFactor;
    return Container(
      key: const Key('appBottomSheetShell'),
      height: height,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: colors.borderHairline)),
      ),
      child: Column(
        children: [
          const AppSheetDragHandle(),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// 弹框顶部居中的下滑方块，视觉与嗅探页菜单弹框一致。
class AppSheetDragHandle extends StatelessWidget {
  const AppSheetDragHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('appBottomSheetHandle'),
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Center(
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: context.appColors.borderHairline,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      ),
    );
  }
}

/// 统一的浏览器/应用底部弹框入口。
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: context.appColors.scrim,
    builder: (sheetCtx) => AppBottomSheetShell(child: builder(sheetCtx)),
  );
}
