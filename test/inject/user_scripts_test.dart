import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/inject/user_scripts.dart';

void main() {
  const UserScript exam = UserScript(
    id: 'demo',
    title: '演示脚本',
    desc: '演示',
    asset: 'assets/inject/demo.js',
    hostSuffixes: <String>['chaoxing.com', 'edu.cn'],
  );

  group('UserScript.matches', () {
    test('空后缀 = 所有页面', () {
      const UserScript any = UserScript(
        id: 'any',
        title: 'any',
        desc: '',
        asset: 'a.js',
      );
      expect(any.matches('https://example.test/'), isTrue);
      expect(any.matches('not a url'), isTrue);
    });

    test('后缀命中主域与子域', () {
      expect(exam.matches('https://chaoxing.com/x'), isTrue);
      expect(exam.matches('https://mooc1.chaoxing.com/exam-ans/x'), isTrue);
      expect(exam.matches('https://www.icourse163.edu.cn/'), isTrue);
    });

    test('不串门：其它域、后缀伪装、空 url', () {
      expect(exam.matches('https://example.test/'), isFalse);
      expect(exam.matches('https://evil-chaoxing.com/'), isFalse);
      expect(exam.matches(''), isFalse);
    });
  });

  group('UserScripts.resolveEnabled', () {
    test('空串 = 默认开启集合', () {
      expect(UserScripts.resolveEnabled(''), UserScripts.defaults().toSet());
      expect(UserScripts.defaults(), contains('exam_unlock_paste'));
    });

    test('全关标记 → 空集', () {
      expect(
        UserScripts.resolveEnabled(AppSettings.injectNoneMarker),
        isEmpty,
      );
    });

    test('显式列表：未知 id 丢弃，空白容忍', () {
      final Set<String> r = UserScripts.resolveEnabled(' exam_unlock_paste , ghost ');
      expect(r, <String>{'exam_unlock_paste'});
    });
  });

  group('UserScripts.compose', () {
    test('只注入「已启用 + 命中域名」的脚本，并带标记', () async {
      final String js = await UserScripts.compose(
        url: 'https://mooc1.chaoxing.com/exam-ans/exam/test',
        enabledIds: <String>{'exam_unlock_paste'},
        load: (String asset) async => '/* src of $asset */',
      );
      expect(js, contains(r'window.__CX_INJECT__'));
      expect(js, contains('"exam_unlock_paste"'));
      expect(js, contains('[cx-inject] exam_unlock_paste'));
      expect(js, contains('/* src of assets/inject/exam_unlock_paste.js */'));
      // 外面包了 try/catch 的 IIFE，单条脚本炸了不影响后面的
      expect(js, contains('(function () {'));
      expect(js, contains('注入失败'));
    });

    test('域名不命中就不注入，但仍写标记', () async {
      final String js = await UserScripts.compose(
        url: 'https://example.test/',
        enabledIds: <String>{'exam_unlock_paste'},
        load: (String asset) async => 'x',
      );
      expect(js, contains('ids: []'));
      expect(js, isNot(contains('[cx-inject] exam_unlock_paste')));
    });

    test('资源读不到只跳过自己', () async {
      final String js = await UserScripts.compose(
        url: 'https://mooc1.chaoxing.com/x',
        enabledIds: <String>{'exam_unlock_paste'},
        load: (String asset) async => throw StateError('missing'),
      );
      expect(js, contains('exam_unlock_paste!load-failed'));
      expect(js, isNot(contains('(function () {')));
    });
  });

  test('describe 在空集时报「无」', () {
    expect(UserScripts.describe(<String>{}), '无');
    expect(
      UserScripts.describe(<String>{'exam_unlock_paste'}),
      contains('考试页解除'),
    );
  });
}