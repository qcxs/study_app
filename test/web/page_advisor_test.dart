import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/web/page_advisor.dart';

/// 网页智能提示：只测纯逻辑（文案标记 → 建议 / App 签到链接）。
/// 全部使用 9 开头合成号段。
void main() {
  const String cookie =
      '_uid=900000001; _tid=900000002; '
      '_mobilewx_fromMyCourse=%2F%2Fwidget-course.chaoxing.com%2Fwidget%2Fweixin%2Fstucourse%2Findex'
      '%3FcourseId%3D930000001%26classId%3D920000001';

  PageAdvice? analyze({
    String url = 'https://i.chaoxing.com',
    String ck = cookie,
    Map<String, Object?> flags = const <String, Object?>{},
    String ua = 'mobile',
  }) {
    return PageAdvisor.analyze(AdviceContext(
      url: url,
      cookie: ck,
      flags: flags,
      uaSurface: ua,
    ));
  }

  group('签到', () {
    test('限制参与终端：拼出 App 专用签到入口', () {
      final PageAdvice? a = analyze(
        url: 'https://mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign'
            '?activeId=9500000000001&puid=900000001',
        flags: <String, Object?>{'signBlocked': true},
      );
      expect(a, isNotNull);
      expect(a!.id, 'sign-terminal-blocked');
      expect(a.actionLabel, '去 App 签到');
      final Uri url = Uri.parse(a.actionUrl!);
      expect(url.host, 'mobilelearn.chaoxing.com');
      expect(url.path, '/newsign/preSign');
      expect(url.queryParameters['activePrimaryId'], '9500000000001');
      expect(url.queryParameters['courseId'], '930000001');
      expect(url.queryParameters['classId'], '920000001');
      expect(url.queryParameters['uid'], '900000001');
      expect(url.queryParameters['tid'], '900000002');
      expect(url.queryParameters['appType'], '15');
    });

    test('缺课程上下文：只给提示，不给按钮', () {
      final PageAdvice? a = analyze(
        url: 'https://mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign'
            '?activeId=9500000000001&puid=900000001',
        ck: '_uid=900000001; _tid=900000002',
        flags: <String, Object?>{'signBlocked': true},
      );
      expect(a, isNotNull);
      expect(a!.actionUrl, isNull);
    });

    test('环境异常 / 已结束：只给提示', () {
      final PageAdvice? env = analyze(flags: <String, Object?>{'signEnvError': true});
      expect(env?.id, 'sign-env-error');
      expect(env?.actionUrl, isNull);

      final PageAdvice? ended = analyze(flags: <String, Object?>{'signEnded': true});
      expect(ended?.id, 'sign-ended');
    });

    test('需要位置信息：推荐 App 通道', () {
      final PageAdvice? a = analyze(
        url: 'https://mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign'
            '?activeId=9500000000002&puid=900000001',
        flags: <String, Object?>{'signLocationRequired': true},
      );
      expect(a?.id, 'sign-location-required');
      expect(a?.actionLabel, '去 App 签到');
      expect(a?.actionUrl, contains('newsign/preSign'));
      expect(a?.actionUrl, contains('activePrimaryId=9500000000002'));
    });

    test('需要位置信息但缺课程上下文：只提示', () {
      final PageAdvice? a = analyze(
        url: 'https://mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign'
            '?activeId=9500000000002&puid=900000001',
        ck: '_uid=900000001; _tid=900000002',
        flags: <String, Object?>{'signLocationRequired': true},
      );
      expect(a?.id, 'sign-location-required');
      expect(a?.actionUrl, isNull);
    });
  });

  group('考试（只提醒）', () {
    test('只允许电脑端：手机 UA 时提醒切到 PC', () {
      final PageAdvice? a = analyze(
        url: 'https://exam-ans.chaoxing.com/exam/test/reVersionTestStartNew',
        flags: <String, Object?>{'examPcOnly': true},
        ua: 'mobile',
      );
      expect(a?.id, 'exam-terminal-pc');
      expect(a?.detail, contains('PC 端'));
      expect(a?.actionUrl, isNull, reason: '只提醒，不给动作');
    });

    test('只允许手机端：PC UA 时提醒切到手机', () {
      final PageAdvice? a = analyze(
        url: 'https://exam-ans.chaoxing.com/exam/phone/task-exam',
        flags: <String, Object?>{'examMobileOnly': true},
        ua: 'pc',
      );
      expect(a?.id, 'exam-terminal-mobile');
      expect(a?.detail, contains('手机端'));
      expect(a?.actionUrl, isNull);
    });

    test('版本过低 / 访问异常：只在考试域名下提醒', () {
      final PageAdvice? low = analyze(
        url: 'https://exam-ans.chaoxing.com/exam/test/x',
        flags: <String, Object?>{'examVersionLow': true},
      );
      expect(low?.id, 'exam-version-low');

      final PageAdvice? abnormal = analyze(
        url: 'https://exam-ans.chaoxing.com/exam/test/x',
        flags: <String, Object?>{'examAccessAbnormal': true},
      );
      expect(abnormal?.id, 'exam-access-abnormal');

      // 非考试页出现同样的字眼，不弹考试提示
      expect(
        analyze(
          url: 'https://i.chaoxing.com',
          flags: <String, Object?>{'examVersionLow': true},
        ),
        isNull,
      );
    });
  });

  test('普通页面没有任何提示', () {
    expect(analyze(), isNull);
  });
}
