import 'package:flutter/material.dart';

import 'package:study_app/core/ui/screen_size_ext.dart';
import 'package:study_app/core/ui/ui_kit.dart';

/// 能力矩阵：哪些已经能用。
class CapabilityGroup extends StatelessWidget {
  const CapabilityGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return SectionCard(
      icon: Icons.grid_view,
      title: '当前能力',
      children: <Widget>[
        _capability(context, '考试（进页 + 答题）',
            '已实现：App UA 过手机端门、桥复刻、CLIENT_FORM_SIGN 签名闭环', cs.primary),
        _capability(context, '交卷签名（PC 端）', '算法已复刻并接通；cxcid / secret 仍待取', cs.error),
        _capability(context, '作业 / 签到 / 扫码确认', '网页壳可用（H5 原样跑，桥已内置）', cs.tertiary),
        _capability(context, '课程学习', '规划中：网页版兜底', cs.outline),
        _capability(context, '消息检测与回复', '规划中：需先反查 dex 协议', cs.outline),
      ],
    );
  }

  Widget _capability(BuildContext context, String name, String state, Color color) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Icon(Icons.circle, size: 7, color: color),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: context.isWide ? 190 : 150,
            child: Text(name, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              state,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
