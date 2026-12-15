import 'package:flutter/material.dart';

/// 登录 Tab 的内容容器：可滚动 + 居中限宽（maxWidth 625）。
///
/// 每个 Tab 面板自己返回 [LoginTabBody]，这样 `AutomaticKeepAliveClientMixin`
/// 直接挂在 TabBarView 的页面根上，切走再切回不丢输入 / 二维码状态。
class LoginTabBody extends StatelessWidget {
  const LoginTabBody({super.key, required this.child});

  final Widget child;

  /// 表单类内容的舒适宽度。
  static const double kTabMaxWidth = 625;

  @override
  Widget build(BuildContext context) {
    final double bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kTabMaxWidth),
          child: child,
        ),
      ),
    );
  }
}
