import 'package:flutter/material.dart';

import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/features/console/favorites.dart';
import 'package:study_app/features/console/history.dart';
import 'package:study_app/features/console/web_console/console_format.dart';

/// 收藏夹 bottom sheet（只管收藏；历史见 [showConsoleHistorySheet]）。
Future<void> showConsoleFavoritesSheet(
  BuildContext context, {
  required String currentUrl,
  required String currentTitle,
  required void Function(WebFavorite favorite) onOpenFavorite,
  required void Function(String message) onToast,
}) {
  final List<WebFavorite> items = WebFavorites.all();
  final ColorScheme cs = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheet) {
      return SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheet).height * 0.62,
          child: Column(
            children: <Widget>[
              _sheetHeader(
                title: '收藏夹',
                trailing: currentUrl.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '收藏当前页',
                        icon: const Icon(Icons.add, size: 20),
                        onPressed: () async {
                          await WebFavorites.add(
                              title: currentTitle, url: currentUrl);
                          if (sheet.mounted) Navigator.of(sheet).pop();
                          onToast('已加入收藏');
                        },
                      ),
              ),
              const Divider(height: 1),
              Expanded(
                child: items.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('还没有收藏', style: TextStyle(fontSize: 12)),
                        ),
                      )
                    : ListView(
                        children: <Widget>[
                          for (final WebFavorite f in items)
                            ListTile(
                              dense: true,
                              leading: Icon(favoriteIcon(f.icon), size: 20),
                              title: Text(f.title,
                                  style: const TextStyle(fontSize: 14)),
                              subtitle: Text(
                                f.url,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (f.policy != UaPolicy.follow)
                                    StatusChip(
                                      text: UaPresets.policyLabel(f.policy),
                                      color: cs.secondary,
                                    ),
                                  if (!f.fixed)
                                    IconButton(
                                      tooltip: '删除',
                                      icon: const Icon(Icons.close, size: 16),
                                      onPressed: () async {
                                        await WebFavorites.remove(f.id);
                                        if (sheet.mounted) {
                                          Navigator.of(sheet).pop();
                                        }
                                      },
                                    ),
                                ],
                              ),
                              onTap: () {
                                Navigator.of(sheet).pop();
                                onOpenFavorite(f);
                              },
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 历史记录 bottom sheet。
Future<void> showConsoleHistorySheet(
  BuildContext context, {
  required void Function(String url) onLoadUrl,
  required void Function(String message) onToast,
}) {
  final List<WebHistoryEntry> history = WebHistory.all();
  final ColorScheme cs = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheet) {
      return SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheet).height * 0.62,
          child: Column(
            children: <Widget>[
              _sheetHeader(
                title: '历史记录',
                trailing: history.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空历史',
                        icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                        onPressed: () async {
                          await WebHistory.clear();
                          if (sheet.mounted) Navigator.of(sheet).pop();
                          onToast('历史已清空');
                        },
                      ),
              ),
              const Divider(height: 1),
              Expanded(
                child: history.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('还没有浏览记录',
                              style: TextStyle(fontSize: 12)),
                        ),
                      )
                    : ListView(
                        children: <Widget>[
                          for (final WebHistoryEntry h in history)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.history, size: 20),
                              title: Text(
                                h.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14),
                              ),
                              subtitle: Text(
                                h.displayUrl,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(h.ageText,
                                      style:
                                          TextStyle(fontSize: 11, color: cs.outline)),
                                  IconButton(
                                    tooltip: '删除这条',
                                    icon: const Icon(Icons.close, size: 16),
                                    onPressed: () async {
                                      await WebHistory.remove(h.url);
                                      if (sheet.mounted) {
                                        Navigator.of(sheet).pop();
                                      }
                                    },
                                  ),
                                ],
                              ),
                              onTap: () {
                                Navigator.of(sheet).pop();
                                onLoadUrl(h.url);
                              },
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 两个面板共用的标题行（左边标题、右边一个动作）。
Widget _sheetHeader({required String title, Widget? trailing}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
