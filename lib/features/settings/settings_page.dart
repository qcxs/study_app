import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ui/screen_size_ext.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/features/settings/settings_group_page.dart';
import 'package:study_app/features/settings/settings_groups.dart';
import 'package:study_app/features/settings/widgets/settings_shell.dart';

/// 设置页（从「我的 → 设置」进来）。
///
/// 布局：
///   * 竖屏 / 窄屏：**分组入口列表**，点一行进 [SettingsGroupPage]；
///   * 宽屏：左栏 280px 分组索引 + 右栏当前分组内容（不跳页）。
///
/// 分组清单只有一份（`settings_groups.dart`），不在这里重复列。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// 宽屏左栏选中的分组
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        Account.instance,
        AppSettings.instance,
        UserProfileStore.instance,
      ]),
      builder: (BuildContext context, Widget? child) {
        final List<SettingsGroup> groups = buildSettingsGroups();
        return Scaffold(
          appBar: AppBar(title: const Text('设置')),
          body: context.isWide ? _buildWide(context, groups) : _buildNarrow(context, groups),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 窄屏：分组入口列表
  // ---------------------------------------------------------------------------
  Widget _buildNarrow(BuildContext context, List<SettingsGroup> groups) {
    return PageBody(
      maxWidth: 760,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: <Widget>[
          for (final SettingsGroup g in groups)
            ListTile(
              leading: Icon(g.icon),
              title: Text(g.title),
              subtitle: g.subtitle == null
                  ? null
                  : Text(
                      g.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openGroup(context, g),
            ),
          const Divider(height: 12),
          const SettingsBrandHeader(),
          const SettingsFooter(),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  void _openGroup(BuildContext context, SettingsGroup group) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SettingsGroupPage(group: group)),
    );
  }

  // ---------------------------------------------------------------------------
  // 宽屏：左栏索引 + 右栏内容
  // ---------------------------------------------------------------------------
  Widget _buildWide(BuildContext context, List<SettingsGroup> groups) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final int index = _index.clamp(0, groups.length - 1);
    return Row(
      children: <Widget>[
        SizedBox(
          width: 280,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: <Widget>[
              const SettingsBrandHeader(compact: true),
              for (int i = 0; i < groups.length; i++)
                ListTile(
                  dense: true,
                  leading: Icon(groups[i].icon, size: 20),
                  title: Text(groups[i].title),
                  subtitle: groups[i].subtitle == null
                      ? null
                      : Text(
                          groups[i].subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  selected: i == index,
                  selectedTileColor: cs.secondaryContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  onTap: () => setState(() => _index = i),
                ),
              const Divider(height: 16),
              const SettingsFooter(),
            ],
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: cs.outlineVariant),
        Expanded(
          child: PageBody(
            maxWidth: 760,
            child: ListView(
              padding: EdgeInsets.zero,
              children: <Widget>[
                SettingsGroupHeader(
                  title: groups[index].title,
                  icon: groups[index].icon,
                ),
                groups[index].builder(context),
                const SizedBox(height: 6),
                const SettingsFooter(),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
