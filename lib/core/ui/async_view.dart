import 'package:flutter/material.dart';

import 'package:study_app/core/ui/ui_kit.dart';

/// 统一的异步页面骨架：loading / error / empty / content。
///
/// 只收口「控制流」，具体内容仍由调用方 [builder] 决定；错误文案与额外动作可配，
/// 避免每个页面重复写一遍 `CircularProgressIndicator` + `InfoBanner` + 重试按钮。
class AsyncView extends StatelessWidget {
  const AsyncView({
    super.key,
    required this.loading,
    required this.isEmpty,
    required this.onRetry,
    required this.builder,
    this.error,
    this.errorTitle = '加载失败',
    this.emptyTitle = '没有内容',
    this.emptyText = '',
    this.extraAction,
    this.padding = const EdgeInsets.all(16),
  });

  final bool loading;
  final bool isEmpty;
  final String? error;
  final VoidCallback onRetry;
  final Widget Function(BuildContext context) builder;
  final String errorTitle;
  final String emptyTitle;
  final String emptyText;

  /// 错误时追加的动作（例如「用网页看」）。
  final Widget? extraAction;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    if (loading && error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return ListView(
        padding: padding,
        children: <Widget>[
          InfoBanner(icon: Icons.cloud_off, title: errorTitle, text: error!),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.tonalIcon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试'),
              ),
              ?extraAction,
            ],
          ),
        ],
      );
    }
    if (isEmpty) {
      return ListView(
        padding: padding,
        children: <Widget>[
          InfoBanner(
            icon: Icons.inbox_outlined,
            title: emptyTitle,
            text: emptyText,
          ),
        ],
      );
    }
    return builder(context);
  }
}
