import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/chapter_api.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/video_api.dart';

const CourseItem _item = CourseItem(
  clazzId: 920000001,
  courseId: 930000001,
  courseName: '示例课程',
  personId: '910000001',
);

void main() {
  test('knowledgeUri：gas/knowledge + card.fields(...).contentcard(all)', () {
    final Uri uri = ChapterService.knowledgeUri(_item, 940000002);
    expect(uri.host, 'mooc1-api.chaoxing.com');
    expect(uri.path, '/gas/knowledge');
    expect(uri.queryParameters['id'], '940000002');
    expect(uri.queryParameters['courseid'], '930000001');
    expect(uri.queryParameters['view'], 'json');
    final String fields = uri.queryParameters['fields'] ?? '';
    expect(fields, contains('card.fields('));
    expect(fields, contains('contentcard(all)'));
    expect(fields, contains('cardorder'));
  });

  test('cardsUri：num 默认 0，可传卡片下标', () {
    final Uri first = VideoService.cardsUri(_item, 940000002);
    expect(first.queryParameters['num'], '0');
    expect(first.queryParameters['knowledgeid'], '940000002');
    final Uri second = VideoService.cardsUri(_item, 940000002, num: 2);
    expect(second.queryParameters['num'], '2');
    expect(second.queryParameters['clazzid'], '920000001');
    expect(second.queryParameters['courseid'], '930000001');
  });

  test('parseCards：读取 card.data[]，按 cardorder 稳定排序，标题回退 knowledgeTitile', () {
    const String body = '''
{"data":[{"id":940000002,"name":"本章小结","layer":2,"card":{"data":[
  {"id":900000003,"title":"第三页","cardorder":2},
  {"id":900000001,"title":"第一页","cardorder":0},
  {"id":900000004,"knowledgeTitile":"无 title 的页","cardorder":1},
  {"id":900000002,"title":"同序后出现","cardorder":1}
]}}]}
''';
    final KnowledgeCardsResult r = ChapterService.parseCards(body, knowledgeId: 940000002);
    expect(r.ok, isTrue);
    expect(r.knowledgeId, 940000002);
    expect(r.title, '本章小结');
    expect(r.count, 4);
    expect(r.cards.map((KnowledgeCardInfo c) => c.id).toList(), <String>[
      '900000001',
      '900000004',
      '900000002',
      '900000003',
    ]);
    expect(r.cards[0].title, '第一页');
    expect(r.cards[1].title, '无 title 的页');
    expect(r.cards.map((KnowledgeCardInfo c) => c.order).toList(), <int>[0, 1, 1, 2]);
  });

  test('parseCards：card.data 为空合法（暂无内容），count=0', () {
    const String body = '{"data":[{"id":940000003,"name":"空节","card":{"data":[]}}]}';
    final KnowledgeCardsResult r = ChapterService.parseCards(body);
    expect(r.ok, isTrue);
    expect(r.count, 0);
    expect(r.knowledgeId, 940000003);
  });

  test('parseCards：非 JSON / 缺 data / data 为空 → 错误', () {
    expect(ChapterService.parseCards('<html>').error, isNotNull);
    expect(ChapterService.parseCards('{}').error, isNotNull);
    expect(ChapterService.parseCards('{"data":[]}').error, isNotNull);
  });
}
