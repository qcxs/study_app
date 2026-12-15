import 'package:flutter/material.dart';

import 'package:study_app/app/open_page.dart';
import 'package:study_app/web/page_advisor.dart';

/// 网页顶部的智能提示条（可关闭；有 actionUrl 时给一个跳转按钮）。
class ConsoleAdviceBanner extends StatelessWidget {
  const ConsoleAdviceBanner({
    super.key,
    required this.advice,
    required this.onDismiss,
  });

  final PageAdvice advice;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.lightbulb_outline, size: 18, color: cs.onSecondaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    advice.title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSecondaryContainer,
                    ),
                  ),
                  Text(
                    advice.detail,
                    style: TextStyle(fontSize: 11, color: cs.onSecondaryContainer),
                  ),
                ],
              ),
            ),
            if (advice.actionUrl != null && advice.actionLabel != null)
              TextButton(
                onPressed: () => openApkPage(
                  context,
                  title: '签到',
                  url: advice.actionUrl!,
                ),
                child: Text(advice.actionLabel!),
              ),
            IconButton(
              tooltip: '关闭提示',
              icon: const Icon(Icons.close, size: 18),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

/// 顶栏分段切换（作业 / 考试…）：页面通过 `CLIENT_SEGMENT_CONTROL` 下发。
class ConsoleSegmentBar extends StatelessWidget {
  const ConsoleSegmentBar({
    super.key,
    required this.segments,
    required this.index,
    required this.onSelected,
  });

  final List<({String title, String option})> segments;
  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: <ButtonSegment<int>>[
              for (int i = 0; i < segments.length; i++)
                ButtonSegment<int>(
                  value: i,
                  label: Text(
                    segments[i].title,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
            ],
            selected: <int>{index},
            onSelectionChanged: (Set<int> picked) {
              if (picked.isNotEmpty) onSelected(picked.first);
            },
          ),
        ),
      ),
    );
  }
}

/// 「更多」菜单里的一行（图标 + 文案）。
class ConsoleMenuRow extends StatelessWidget {
  const ConsoleMenuRow(this.icon, this.text, {super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 18),
        const SizedBox(width: 10),
        Text(text),
      ],
    );
  }
}
