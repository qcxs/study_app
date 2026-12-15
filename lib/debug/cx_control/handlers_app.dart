import 'dart:developer' as developer;

import 'package:flutter/material.dart' show ThemeMode;

import 'package:study_app/app/app_navigator.dart';
import 'package:study_app/app/app_tabs.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/debug/cx_control/cx_handler.dart';
import 'package:study_app/features/account/login_page.dart';
import 'package:study_app/features/console/web_console_page.dart';

/// 导航与设置类扩展：tab / open / login / pop / settings。
final List<CxHandlerEntry> cxAppHandlers = <CxHandlerEntry>[
  CxHandlerEntry('tab', _onTab),
  CxHandlerEntry('open', _onOpen),
  CxHandlerEntry('login', _onLogin),
  CxHandlerEntry('pop', _onPop),
  CxHandlerEntry('settings', _onSettings),
];

Future<developer.ServiceExtensionResponse> _onTab(Map<String, String> params) async {
  final bool ok = AppTabs.select(params['tab'] ?? params['index']);
  return cxJson(<String, Object?>{
    'ok': ok,
    'tab': AppTabs.label,
    'tabIndex': AppTabs.index.value,
  });
}

Future<developer.ServiceExtensionResponse> _onOpen(Map<String, String> params) async {
  final String url = (params['url'] ?? '').trim();
  if (url.isEmpty) {
    return cxError('缺 url');
  }
  final String title = params['title']?.trim().isNotEmpty == true
      ? params['title']!.trim()
      : '网页控制台';
  AppNavigator.push<void>(WebConsolePage(title: title, initialUrl: url));
  return cxJson(<String, Object?>{'ok': true, 'url': url, 'title': title});
}

Future<developer.ServiceExtensionResponse> _onLogin(Map<String, String> _) async {
  AppNavigator.push<void>(const LoginPage());
  return cxJson(<String, Object?>{'ok': true, 'page': 'LoginPage'});
}

Future<developer.ServiceExtensionResponse> _onPop(Map<String, String> _) async {
  AppNavigator.popToRoot();
  return cxJson(<String, Object?>{'ok': true});
}

Future<developer.ServiceExtensionResponse> _onSettings(
    Map<String, String> params) async {
  final AppSettings s = AppSettings.instance;
  final String key = (params['key'] ?? '').trim();
  final String value = (params['value'] ?? '').trim();
  switch (key) {
    case 'uaMode':
      final UaMode? m = UaMode.values.where((UaMode e) => e.name == value).firstOrNull;
      if (m == null) break;
      await s.setUaMode(m);
      return cxJson(<String, Object?>{
        'ok': true,
        'uaMode': s.uaMode.name,
        'ua': s.resolveUserAgent(),
      });
    case 'themeMode':
      final ThemeMode? t =
          ThemeMode.values.where((ThemeMode e) => e.name == value).firstOrNull;
      if (t == null) break;
      await s.setThemeMode(t);
      return cxJson(<String, Object?>{'ok': true, 'theme': s.themeMode.name});
    case 'assumeLoggedIn':
      final bool? b = value == 'true' ? true : (value == 'false' ? false : null);
      if (b == null) break;
      await s.setAssumeLoggedIn(b);
      return cxJson(<String, Object?>{'ok': true, 'assumeLoggedIn': s.assumeLoggedIn});
    default:
      break;
  }
  return cxError(
      '不支持的 key/value：$key=$value（可用 uaMode/themeMode/assumeLoggedIn）');
}
