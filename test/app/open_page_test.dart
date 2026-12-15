import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/app/open_page.dart';

void main() {
  // 这些地址是「从考试列表点进去」那一瞬的票据，历史/收藏里存了也进不去：
  // 服务端会回落到 examcode/examnotes 的 failPage，文案是写死的「只允许手机APP考试」。
  group('isOneTimeExamEntryUrl', () {
    test('手机端考试入口 task-exam（带 enc_task）', () {
      expect(
        isOneTimeExamEntryUrl(
          'https://mooc1.chaoxing.com/exam-ans/exam/phone/task-exam'
          '?taskrefId=7054130&courseId=247345021&classId=108692981'
          '&userId=292679477&role=&source=0&enc_task=0cf57d5b&cpi=388903654&vx=1',
        ),
        isTrue,
      );
    });

    test('考试码页 examcode', () {
      expect(
        isOneTimeExamEntryUrl(
          'https://mooc1.chaoxing.com/exam-ans/exam/test/examcode/examnotes'
          '?reset=true&examId=7054130&courseId=247345021&classId=108692981',
        ),
        isTrue,
      );
    });

    test('任意带 enc_task 的考试地址', () {
      expect(
        isOneTimeExamEntryUrl(
          'https://mooc1.chaoxing.com/exam-ans/exam/phone/start'
          '?courseId=1&classId=2&enc_task=abc',
        ),
        isTrue,
      );
    });

    test('考试列表 / 答题页 / 非超星域名不算一次性入口', () {
      expect(
        isOneTimeExamEntryUrl(
          'https://mooc1.chaoxing.com/exam-ans/exam/phone/task-list'
          '?courseId=1&classId=2&cpi=0&vx=1&curTop=2',
        ),
        isFalse,
      );
      expect(
        isOneTimeExamEntryUrl(
          'https://mooc1.chaoxing.com/exam-ans/exam/test/reVersionTestStartNew'
          '?courseId=1&classId=2&tId=3&id=4&enc=abc&protocol_v=1',
        ),
        isFalse,
      );
      expect(
        isOneTimeExamEntryUrl(
          'https://example.com/exam/phone/task-exam?enc_task=abc',
        ),
        isFalse,
      );
    });
  });

  group('examListUrlFrom', () {
    test('从一次性入口抠出手机端考试列表', () {
      expect(
        examListUrlFrom(
          'https://mooc1.chaoxing.com/exam-ans/exam/phone/task-exam'
          '?taskrefId=7054130&courseId=247345021&classId=108692981&enc_task=x',
        ),
        'https://mooc1.chaoxing.com/exam-ans/exam/phone/task-list'
        '?courseId=247345021&classId=108692981&cpi=0&vx=1&curTop=2',
      );
    });

    test('缺 courseId/classId 时返回 null（不给用户开一个空列表）', () {
      expect(
        examListUrlFrom(
          'https://mooc1.chaoxing.com/exam-ans/exam/phone/task-exam?enc_task=x',
        ),
        isNull,
      );
      expect(examListUrlFrom('not a url'), isNull);
    });
  });
}
