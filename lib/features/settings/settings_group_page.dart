import 'package:flutter/material.dart';

import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/features/settings/settings_groups.dart';
import 'package:study_app/features/settings/widgets/settings_shell.dart';

/// 单个设置分组的内容页（窄屏从设置页点进来）。
///
/// 宽屏不用它 —— 宽屏是「左栏分组 + 右栏内容」，见 `settings_page.dart`。
class SettingsGroupPage extends StatelessWidget {
  const SettingsGroupPage({super.key, required this.group});

  final SettingsGroup group;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(group.title)),
      body: PageBody(
        maxWidth: 760,
        child: ListView(
          padding: EdgeInsets.zero,
          children: <Widget>[
            SettingsGroupHeader(title: group.title, icon: group.icon),
            group.builder(context),
            const SizedBox(height: 6),
            const SettingsFooter(),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
