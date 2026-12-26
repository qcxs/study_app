import 'package:flutter/material.dart';

import 'package:study_app/features/console/web_console/console_widgets.dart';

/// 网页控制台顶栏：标题（点击改地址）+ 刷新 / 信息 / 更多菜单 + 分段条 + 加载进度。
///
/// 从 `WebConsolePage.build` 抽出的纯展示组件；所有动作由 [WebConsoleState] 以回调传入，
/// 不持有 WebView / 会话状态，便于单测与后续调整顶栏布局。
class ConsoleTopBar extends StatelessWidget implements PreferredSizeWidget {
  const ConsoleTopBar({
    super.key,
    required this.embedded,
    required this.displayTitle,
    required this.hostLabel,
    required this.progress,
    required this.segments,
    required this.segmentIndex,
    required this.onSegmentSelected,
    required this.extraActions,
    required this.showBookmarks,
    required this.onBack,
    required this.onTitleTap,
    required this.onReload,
    required this.onInfo,
    required this.onFavorites,
    required this.onHistory,
    required this.onLocations,
    required this.onSettings,
    required this.onExit,
  });

  final bool embedded;
  final String displayTitle;
  final String hostLabel;
  final double progress;
  final List<({String title, String option})> segments;
  final int segmentIndex;
  final ValueChanged<int> onSegmentSelected;
  final List<Widget> extraActions;
  final bool showBookmarks;
  final VoidCallback onBack;
  final VoidCallback onTitleTap;
  final VoidCallback onReload;
  final VoidCallback onInfo;
  final VoidCallback onFavorites;
  final VoidCallback onHistory;
  final VoidCallback onLocations;
  final VoidCallback onSettings;
  final VoidCallback onExit;

  double get _bottomHeight => segments.isEmpty ? 3 : 52;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + _bottomHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      automaticallyImplyLeading: false,
      leading: embedded
          ? null
          : IconButton(
              tooltip: '返回',
              icon: const Icon(Icons.arrow_back, size: 20),
              onPressed: onBack,
            ),
      titleSpacing: embedded ? 12 : 0,
      title: InkWell(
        // 点标题 = 改地址
        onTap: onTitleTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              Text(
                hostLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        ...extraActions,
        IconButton(
          tooltip: '刷新',
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: onReload,
        ),
        IconButton(
          tooltip: '状态 / 自检 / 日志',
          icon: const Icon(Icons.info_outline, size: 22),
          onPressed: onInfo,
        ),
        PopupMenuButton<String>(
          tooltip: '更多',
          icon: const Icon(Icons.more_vert),
          onSelected: (String id) {
            switch (id) {
              case 'favorites':
                onFavorites();
                break;
              case 'history':
                onHistory();
                break;
              case 'locations':
                onLocations();
                break;
              case 'settings':
                onSettings();
                break;
              case 'exit':
                // 直接退出本页：不调用 goBack，页面不会再退一层
                onExit();
                break;
            }
          },
          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
            if (showBookmarks)
              const PopupMenuItem<String>(
                value: 'favorites',
                child: ConsoleMenuRow(Icons.star_outline, '收藏夹'),
              ),
            if (showBookmarks)
              const PopupMenuItem<String>(
                value: 'history',
                child: ConsoleMenuRow(Icons.history, '历史记录'),
              ),
            const PopupMenuItem<String>(
              value: 'locations',
              child: ConsoleMenuRow(Icons.place_outlined, '位置库'),
            ),
            const PopupMenuItem<String>(
              value: 'settings',
              child: ConsoleMenuRow(Icons.tune, '桥设置'),
            ),
            const PopupMenuDivider(),
            const PopupMenuItem<String>(
              value: 'exit',
              child: ConsoleMenuRow(Icons.exit_to_app, '退出'),
            ),
          ],
        ),
      ],
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(_bottomHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (segments.isNotEmpty)
              ConsoleSegmentBar(
                segments: segments,
                index: segmentIndex,
                onSelected: onSegmentSelected,
              ),
            SizedBox(
              height: 3,
              child: progress > 0 && progress < 1
                  ? LinearProgressIndicator(value: progress, minHeight: 3)
                  : const SizedBox(height: 3),
            ),
          ],
        ),
      ),
    );
  }
}
