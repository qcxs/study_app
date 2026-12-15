import 'dart:developer' as developer;

import 'package:study_app/app/app_tabs.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/core/api/version_watch.dart';
import 'package:study_app/debug/cx_control/cx_handler.dart';
import 'package:study_app/features/console/favorites.dart';
import 'package:study_app/features/console/history.dart';

/// 状态类扩展：state / versions。
final List<CxHandlerEntry> cxStateHandlers = <CxHandlerEntry>[
  CxHandlerEntry('state', _onState),
  CxHandlerEntry('versions', _onVersions),
];

Future<developer.ServiceExtensionResponse> _onState(Map<String, String> _) async {
  final AppSettings s = AppSettings.instance;
  final String ua = s.resolveUserAgent();
  return cxJson(<String, Object?>{
    'tab': AppTabs.label,
    'tabIndex': AppTabs.index.value,
    'tabs': AppTabs.labels,
    'loggedIn': Account.instance.loggedIn,
    'uid': Account.instance.uid,
    'account': Account.instance.describe(),
    'accountCount': Account.instance.accounts.length,
    'accounts': Account.instance.accounts
        .map((e) => <String, Object?>{
              'uid': e.uid,
              'name': e.displayName,
              'active': e.uid == Account.instance.activeUid,
              'hasSso': e.hasSso,
            })
        .toList(),
    'cookieFields': Account.parseCookieHeader(Account.instance.cookie).length,
    'uaMode': s.uaMode.name,
    'uaPreset': s.uaPresetId,
    'ua': ua,
    'signatureRequired': UaPresets.requiresSignature(ua),
    'theme': s.themeMode.name,
    'assumeLoggedIn': s.assumeLoggedIn,
    'historyCount': WebHistory.all().length,
    'favorites': WebFavorites.all().map((WebFavorite f) => f.title).toList(),
    'pcVersion': s.pcVersionForUa,
    'apkVersion': s.apkVersionForUa,
    'pcVersionFromNet': s.versionInfo.pcVersion,
    'apkVersionFromNet': s.versionInfo.apkVersion,
    'versionsCheckedAt': s.versionInfo.checkedAt,
    'versionsError': s.versionInfo.error,
    'autoVersionCheck': s.autoVersionCheck,
    'userName': UserProfileStore.instance.profile.name,
    'userSchool': UserProfileStore.instance.profile.school,
    'userAvatar': UserProfileStore.instance.avatarUrl,
    'userProfileAt': UserProfileStore.instance.profile.updatedAt,
  });
}

/// `ext.cxapp.versions`：立即探测线上最新版本（PC + APK）。
///
/// 参数 `force`（默认 true）为 false 时按"是否过期"决定。
Future<developer.ServiceExtensionResponse> _onVersions(
    Map<String, String> params) async {
  final AppSettings s = AppSettings.instance;
  final bool force = (params['force'] ?? 'true') != 'false';
  final UaVersionInfo info = await s.refreshVersions(force: force);
  return cxJson(<String, Object?>{
    'ok': info.hasAny,
    'pcVersion': s.pcVersionForUa,
    'apkVersion': s.apkVersionForUa,
    'pcDownloadUrl': info.pcDownloadUrl,
    'apkDownloadUrl': info.apkDownloadUrl,
    'checkedAt': info.checkedAt,
    'error': info.error,
    'ua': s.resolveUserAgent(),
  });
}
