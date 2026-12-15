import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/net/cx_headers.dart';
import 'package:study_app/core/net/cx_ua.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/features/console/web_console_page.dart';

void main() {
  setUp(() async {
    await AppSettings.instance.load();
    await AppSettings.instance.setUaMode(UaMode.mobile);
  });

  test('CxUa.pick 按 scope 选 UA', () {
    expect(
      CxUa.pick(CxUaScope.apk, apk: 'APK-UA', browser: 'BROWSER-UA'),
      'APK-UA',
    );
    expect(
      CxUa.pick(CxUaScope.browser, apk: 'APK-UA', browser: 'BROWSER-UA'),
      'BROWSER-UA',
    );
  });

  test('APK 档 UA 固定为手机 App 形态（含 ChaoXingStudy / schild）', () {
    final String ua = CxUa.apk();
    expect(ua, contains('com.chaoxing.mobile/ChaoXingStudy_'));
    expect(ua, contains('(schild:'));
  });

  test('CxHeaders.api 默认走 APK 档，可显式指定浏览器档', () {
    final Map<String, String> apk = CxHeaders.api();
    expect(apk['User-Agent'], CxUa.apk());
    expect(apk['Referer'], 'https://mooc1-api.chaoxing.com/');

    final Map<String, String> browser = CxHeaders.api(
      scope: CxUaScope.browser,
      referer: 'https://i.chaoxing.com/',
    );
    expect(browser['User-Agent'], CxUa.browser());
  });

  test('APK 档不随全局 UA 档位变化', () async {
    await AppSettings.instance.setUaMode(UaMode.pc);
    final String apkOnPc = CxUa.apk();

    // 全局切到 PC 端：APK 档纹丝不动，浏览器档跟着变
    expect(CxUa.apk(), apkOnPc);
    expect(CxUa.apk(), contains('_android_phone_'));
    expect(CxUa.browser(), contains('chaoxingExamPc_electron'));

    await AppSettings.instance.setUaMode(UaMode.mobile);
    expect(CxUa.browser(), contains('_android_phone_'));
  });

  test('WebConsolePage.apk 固定手机 UA（不随档位）', () {
    final WebConsolePage page =
        WebConsolePage.apk(initialUrl: 'https://example.com');
    expect(page.userAgentOverride, CxUa.apk());
    expect(page.userAgentOverride, contains('_android_phone_'));
  });

  test('agentCode 可覆盖（含自填 999），清空后回预设 343', () async {
    await AppSettings.instance.setUaMode(UaMode.mobile);
    await AppSettings.instance.setUaPreset(UaPresets.mobileDefaultId);

    await AppSettings.instance.setAgentCodeOverride('999');
    expect(AppSettings.instance.resolveUserAgent(), contains('_999 '));
    expect(CxUa.apk(), contains('_999 '));

    await AppSettings.instance.setAgentCodeOverride('');
    expect(AppSettings.instance.resolveUserAgent(), contains('_343 '));
  });
}
