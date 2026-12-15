import 'package:flutter/material.dart';

import 'package:study_app/core/ui/screen_size_ext.dart';

/// 页面内容宽度约束。
///
/// 宽屏下把内容限制在 [maxWidth] 内并居中：桌面窗口经常被拉到 1600+ 宽，
/// 不约束的话一行文字会横跨 150 像素/字，读起来非常累。
///
/// 用法：`PageBody(child: ListView(...))`，或在自己的 AppBar 下方包一层。
class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.child,
    this.maxWidth = kReadingMaxWidth,
    this.padding,
  });

  /// 表单/列表类页面（设置、入口列表）的舒适宽度。
  static const double kReadingMaxWidth = 900;

  /// 网页/控制台类页面的宽度上限（更宽，留给 WebView）。
  static const double kWideMaxWidth = 1280;

  final Widget child;
  final double maxWidth;

  /// 覆盖内边距；默认按档位给（窄 12 / 宽 24）。
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final bool wide = context.isWide;
    final EdgeInsetsGeometry pad = padding ??
        EdgeInsets.fromLTRB(wide ? 24 : 12, 12, wide ? 24 : 12, 12);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: pad, child: child),
      ),
    );
  }
}

/// 一张带标题的分组卡片（设置页 / 说明页通用）。
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.icon,
    this.subtitle,
    this.trailing,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(12, 10, 12, 12),
    this.color,
  });

  final String? title;
  final IconData? icon;
  final String? subtitle;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return Card(
      color: color,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (title != null || icon != null || trailing != null) ...<Widget>[
              Row(
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 18, color: cs.primary),
                    const SizedBox(width: 6),
                  ],
                  if (title != null)
                    Expanded(
                      child: Text(
                        title!,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  ?trailing,
                ],
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 8),
            ],
            ...children,
          ],
        ),
      ),
    );
  }
}

/// 一行「标签 : 值」，长值自动换行（超长 UA 就靠它）。
class KvRow extends StatelessWidget {
  const KvRow(
    this.label,
    this.value, {
    super.key,
    this.labelWidth = 96,
    this.mono = false,
    this.valueColor,
    this.trailing,
  });

  final String label;
  final String value;
  final double labelWidth;
  final bool mono;
  final Color? valueColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                color: valueColor,
                fontFamily: mono ? 'monospace' : null,
                height: 1.45,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 状态小胶囊（顶栏状态条、能力矩阵用）。
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.text,
    this.color,
    this.icon,
    this.dense = true,
  });

  final String text;
  final Color? color;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color base = color ?? theme.colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 3 : 5),
      decoration: BoxDecoration(
        color: base.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: base.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 12, color: base),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(
              color: base,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// 提示条（「规划中」「这一步需要什么」这类说明）。
class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.text,
    this.title,
    this.icon = Icons.info_outline,
    this.tone = BannerTone.info,
  });

  final String text;
  final String? title;
  final IconData icon;
  final BannerTone tone;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final (Color bg, Color fg) = switch (tone) {
      BannerTone.info => (cs.secondaryContainer, cs.onSecondaryContainer),
      BannerTone.warn => (cs.tertiaryContainer, cs.onTertiaryContainer),
      BannerTone.danger => (cs.errorContainer, cs.onErrorContainer),
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (title != null) ...<Widget>[
                  Text(
                    title!,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  text,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: fg, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum BannerTone { info, warn, danger }

/// 项目符号列表。
class BulletList extends StatelessWidget {
  const BulletList(this.items, {super.key, this.fontSize = 12});

  final List<String> items;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final String s in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.circle,
                    size: 5,
                    color: theme.colorScheme.outline,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(fontSize: fontSize, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 响应式卡片网格：窄屏 1 列，宽屏 2 列（入口列表用）。
///
/// 不用 GridView 是因为条目高度不一致；`Wrap` + 定宽分数更好控。
class CardGrid extends StatelessWidget {
  const CardGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.minItemWidth = 320,
    this.maxColumns = 2,
    this.spacing = 10,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final double minItemWidth;
  final int maxColumns;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        int columns = (width / minItemWidth).floor().clamp(1, maxColumns);
        if (width < 600) columns = 1;
        if (columns <= 1) {
          return Column(
            children: <Widget>[
              for (int i = 0; i < itemCount; i++)
                Padding(
                  padding: EdgeInsets.only(bottom: spacing),
                  child: itemBuilder(context, i),
                ),
            ],
          );
        }
        final double itemWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: <Widget>[
            for (int i = 0; i < itemCount; i++)
              SizedBox(
                width: itemWidth,
                child: itemBuilder(context, i),
              ),
          ],
        );
      },
    );
  }
}