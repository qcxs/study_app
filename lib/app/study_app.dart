import 'package:flutter/material.dart';

import 'package:study_app/app/app_navigator.dart';
import 'package:study_app/app/app_shell.dart';
import 'package:study_app/web/web_exit_guard.dart';
import 'package:study_app/core/settings/app_settings.dart';

/// 学习通跨平台客户端的根组件。
///
/// UI 约定：
///   * Material 3 + 单一种子色（学习通蓝），浅/深两套自动派生；
///   * AppBar 扁平（`elevation 0` + 透明 surfaceTint），列表滚动时只加一条细分隔线；
///   * 卡片圆角 12、无阴影、间距统一由 `SectionCard` 负责；
///   * 主题模式（跟随系统/浅色/深色）持久化在 [AppSettings]。
class StudyApp extends StatelessWidget {
  const StudyApp({super.key});

  static const Color seed = Color(0xFF1E6FBF);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (BuildContext context, Widget? child) {
        return MaterialApp(
          title: '学习通 Study',
          debugShowCheckedModeBanner: false,
          // debug 控制面（ext.cxapp.open / pop）靠这把 key 找 NavigatorState
          navigatorKey: AppNavigator.key,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: AppSettings.instance.themeMode,
          home: const WebViewExitGuard(child: AppShell()),
        );
      },
    );
  }

  static ThemeData buildTheme(Brightness brightness) {
    final bool dark = brightness == Brightness.dark;
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    final ThemeData base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.adaptivePlatformDensity,
    );
    final TextTheme text = base.textTheme;

    return base.copyWith(
      scaffoldBackgroundColor:
          dark ? scheme.surface : scheme.surfaceContainerLowest,
      textTheme: text.copyWith(
        // 中文正文行高给足，密排的数字/英文才不挤
        bodySmall: text.bodySmall?.copyWith(height: 1.45),
        bodyMedium: text.bodyMedium?.copyWith(height: 1.5),
        titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        surfaceTintColor: Colors.transparent,
        backgroundColor: dark ? scheme.surface : scheme.surfaceContainerLowest,
        titleTextStyle: text.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 22),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        elevation: 0.5,
        backgroundColor: dark ? scheme.surfaceContainer : scheme.surface,
        indicatorColor: scheme.secondaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (Set<WidgetState> states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: dark ? scheme.surfaceContainer : scheme.surface,
        indicatorColor: scheme.secondaryContainer,
        selectedLabelTextStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontSize: 11,
          color: scheme.onSurfaceVariant,
        ),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      dividerTheme: DividerThemeData(
        space: 1,
        thickness: 1,
        color: scheme.outlineVariant.withValues(alpha: dark ? 0.4 : 0.7),
      ),
      listTileTheme: const ListTileThemeData(
        dense: false,
        visualDensity: VisualDensity.compact,
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: WidgetStatePropertyAll<TextStyle>(
            (text.bodySmall ?? const TextStyle()).copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide(color: scheme.outlineVariant),
      ),
    );
  }
}