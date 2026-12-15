import 'package:flutter/material.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/features/settings/widgets/account_group.dart';
import 'package:study_app/features/settings/widgets/appearance_group.dart';
import 'package:study_app/features/settings/widgets/bridge_group.dart';
import 'package:study_app/features/settings/widgets/capability_group.dart';
import 'package:study_app/features/settings/widgets/env_group.dart';
import 'package:study_app/features/settings/widgets/inject_group.dart';
import 'package:study_app/features/settings/widgets/ua_group.dart';
import 'package:study_app/features/settings/widgets/web_group.dart';

/// 一个设置分组：标题 + 图标 + 内容构造器。
///
/// 清单只此一份（[buildSettingsGroups]）：设置页的入口列表、宽屏右栏、
/// 单组详情页都从它取，避免"两套分组清单"。
@immutable
class SettingsGroup {
  const SettingsGroup({
    required this.id,
    required this.title,
    required this.icon,
    required this.builder,
    this.subtitle,
  });

  /// 稳定 id（调试面 / 测试用，别改）。
  final String id;
  final String title;
  final IconData icon;

  /// 入口列表里的一句话说明（可为空）。
  final String? subtitle;

  final Widget Function(BuildContext context) builder;
}

/// 构建分组清单（每次调用都取最新状态：副标题里有昵称 / 当前 UA 档位）。
List<SettingsGroup> buildSettingsGroups() {
  final UserProfileStore profile = UserProfileStore.instance;
  final AppSettings settings = AppSettings.instance;
  return <SettingsGroup>[
    SettingsGroup(
      id: 'account',
      title: '账号',
      icon: Icons.account_circle_outlined,
      subtitle: profile.displayName,
      builder: (_) => const AccountGroup(),
    ),
    SettingsGroup(
      id: 'ua',
      title: '客户端身份（UA）',
      icon: Icons.badge_outlined,
      subtitle: settings.describe(),
      builder: (_) => const UaGroup(),
    ),
    SettingsGroup(
      id: 'web',
      title: '网页与登录',
      icon: Icons.language,
      subtitle: 'Cookie 登录 / 登录态 / 网页控制台',
      builder: (_) => const WebGroup(),
    ),
    SettingsGroup(
      id: 'appearance',
      title: '外观与界面',
      icon: Icons.palette_outlined,
      subtitle: '主题模式 / 布局',
      builder: (_) => const AppearanceGroup(),
    ),
    SettingsGroup(
      id: 'bridge',
      title: '桥行为',
      icon: Icons.cable_outlined,
      subtitle: '登录态应答等',
      builder: (_) => const BridgeGroup(),
    ),
    SettingsGroup(
      id: 'inject',
      title: '注入脚本',
      icon: Icons.extension_outlined,
      subtitle: '解页面限制的用户脚本',
      builder: (_) => const InjectGroup(),
    ),
    SettingsGroup(
      id: 'env',
      title: '运行环境',
      icon: Icons.memory_outlined,
      subtitle: '平台 / 后端 / 存储',
      builder: (_) => const EnvGroup(),
    ),
    SettingsGroup(
      id: 'capability',
      title: '能力矩阵',
      icon: Icons.grid_view_outlined,
      subtitle: '哪些已经能用',
      builder: (_) => const CapabilityGroup(),
    ),
  ];
}
