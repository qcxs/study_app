import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/settings/host_config.dart';
import 'package:study_app/core/ua/ua_presets.dart';
/// 设置层（AppStore + AppSettings + HostConfig.defaults）的落盘行为。
///
/// 用临时目录顶替真实数据目录，不碰用户 `%APPDATA%`。
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('study_app_settings_test');
    AppPaths.debugSetDataDir(tmp.path);
    await AppStore.instance.init();
    await AppSettings.instance.load();
  });

  tearDownAll(() {
    AppPaths.debugSetDataDir(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {
      // 忽略
    }
  });

  group('AppStore', () {
    test('落盘生效（persistent = true，文件在临时目录）', () {
      expect(AppStore.instance.persistent, isTrue);
      expect(AppStore.instance.filePath, contains('study_app_settings_test'));
      expect(AppStore.instance.filePath, endsWith(AppStore.dbFileName));
    });

    test('写入后能从快照读到，且类型转换安全', () async {
      await AppStore.instance.set('demo.bool', true);
      await AppStore.instance.set('demo.str', 'hello');
      expect(AppStore.instance.getBool('demo.bool', false), isTrue);
      expect(AppStore.instance.getString('demo.str', ''), 'hello');
      // 类型不匹配 → 取到 fallback
      expect(AppStore.instance.getInt('demo.str', 7), 7);
      expect(AppStore.instance.getString('demo.missing', 'fallback'), 'fallback');
    });

    test('set(null) 是删除', () async {
      await AppStore.instance.set('demo.temp', 1);
      await AppStore.instance.set('demo.temp', null);
      expect(AppStore.instance.get<int>('demo.temp'), isNull);
    });
  });

  group('AppSettings', () {
    test('首次 load 生成本安装的 uniqueId（32 hex）并落盘', () async {
      final String id = AppSettings.instance.uniqueId;
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(id), isTrue);
      expect(AppStore.instance.getString(AppSettings.keyUniqueId, ''), id);
    });

    test('档位持久化：写 pc → 读回来还是 pc', () async {
      await AppSettings.instance.setUaMode(UaMode.pc);
      expect(AppStore.instance.getString(AppSettings.keyUaMode, ''), 'pc');
      expect(AppSettings.instance.uaSurface, CxSurface.pc);
      await AppSettings.instance.setUaMode(UaMode.mobile);
      expect(AppStore.instance.getString(AppSettings.keyUaMode, ''), 'mobile');
      expect(AppSettings.instance.uaSurface, CxSurface.mobile);
    });

    test('手机档解析出手机 App UA（带本机 uniqueId）', () async {
      await AppSettings.instance.setUaMode(UaMode.mobile);
      final String ua = AppSettings.instance.resolveUserAgent();
      expect(ua, contains('_android_phone_'));
      expect(ua, contains(AppSettings.instance.uniqueId));
    });

    test('主题模式持久化', () async {
      await AppSettings.instance.setThemeMode(ThemeMode.dark);
      expect(AppSettings.instance.themeMode, ThemeMode.dark);
      expect(AppStore.instance.getString(AppSettings.keyThemeMode, ''), 'dark');
      await AppSettings.instance.setThemeMode(ThemeMode.system);
    });

    test('提登录态应答开关持久化', () async {
      await AppSettings.instance.setAssumeLoggedIn(false);
      expect(AppStore.instance.getBool(AppSettings.keyAssumeLoggedIn, true), isFalse);
      await AppSettings.instance.setAssumeLoggedIn(true);
    });

    test('HostConfig.defaults() 跟随设置（UA + 登录态应答）', () async {
      await AppSettings.instance.setUaMode(UaMode.mobile);
      await AppSettings.instance.setAssumeLoggedIn(false);
      final HostConfig cfg = HostConfig.defaults();
      expect(cfg.userAgent, AppSettings.instance.resolveUserAgent());
      expect(cfg.assumeLoggedIn, isFalse);
      expect(HostConfig.assumeLoggedInDefault, isFalse);
      await AppSettings.instance.setAssumeLoggedIn(true);
    });

    test('换设备 id 会改变 UA 里的 uniqueId 段', () async {
      final String before = AppSettings.instance.uniqueId;
      await AppSettings.instance.regenerateUniqueId();
      final String after = AppSettings.instance.uniqueId;
      expect(after, isNot(before));
      expect(after.length, 32);
    });

    test('手动设置 uniqueId：合法才写入，非法拒绝', () async {
      final AppSettings s = AppSettings.instance;
      final String before = s.uniqueId;
      final String synthetic = '9' * 32;
      expect(await s.setUniqueId(synthetic), isTrue);
      expect(s.uniqueId, synthetic);
      expect(AppStore.instance.getString(AppSettings.keyUniqueId, ''), synthetic);
      expect(await s.setUniqueId('not-hex'), isFalse);
      expect(s.uniqueId, synthetic);
      expect(AppSettings.isValidUniqueId('ABCDEF0123456789ABCDEF0123456789'), isTrue);
      await s.setUniqueId(before);
    });
  });
}