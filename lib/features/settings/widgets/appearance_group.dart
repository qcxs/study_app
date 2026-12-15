import 'package:flutter/material.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ui/screen_size_ext.dart';
import 'package:study_app/core/ui/ui_kit.dart';

/// 外观与界面：主题模式 + 当前窗口/布局档位。
class AppearanceGroup extends StatelessWidget {
  const AppearanceGroup({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (BuildContext context, Widget? child) {
        final AppSettings s = AppSettings.instance;
        final Size size = context.screenSize;
        return SectionCard(
          icon: Icons.contrast,
          title: '主题与布局',
          children: <Widget>[
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const <ButtonSegment<ThemeMode>>[
                ButtonSegment<ThemeMode>(value: ThemeMode.system, label: Text('跟随系统')),
                ButtonSegment<ThemeMode>(value: ThemeMode.light, label: Text('浅色')),
                ButtonSegment<ThemeMode>(value: ThemeMode.dark, label: Text('深色')),
              ],
              selected: <ThemeMode>{s.themeMode},
              onSelectionChanged: (Set<ThemeMode> v) => s.setThemeMode(v.first),
            ),
            const SizedBox(height: 10),
            KvRow(
              '当前窗口',
              '${size.width.toStringAsFixed(0)} × ${size.height.toStringAsFixed(0)}',
              labelWidth: 78,
            ),
            KvRow(
              '布局档位',
              context.isWide
                  ? '宽屏：侧栏导航 + 双栏设置'
                  : (context.isPortrait ? '竖屏：底栏导航 + 单列' : '横屏窄档：侧栏导航 + 单列'),
              labelWidth: 78,
            ),
            const SizedBox(height: 4),
            Text(
              '布局只看窗口宽高比（600 / 900 两个断点），不跟设备类型绑定：'
              '桌面窗口拉窄会切回底栏，平板竖拿也不会出现侧栏。',
              style: TextStyle(
                fontSize: 11,
                height: 1.45,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        );
      },
    );
  }
}
