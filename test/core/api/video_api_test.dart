import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/video_api.dart';

/// `/ananas/status` 真机响应。
const String _statusBody = '''
{"length":990000001,"thumbnailsEnc":"90000000000000000000000000000003",
 "screenshot":"https://p2.cldisk.com/sv-w8/video/75/3a/d3/ea6c/snapshot.jpg",
 "dtoken":"90000000000000000000000000000002","duration":2887,
 "mp3":"https://s2.cldisk.com/sv-w8/video/75/3a/d3/ea6c/mp3/",
 "download":"http://d0.cldisk.com/download/ea6c?at_=1797165869060&ak_=e7f9&ad_=2f8c",
 "filename":"示例视频.mp4","crc":"9000000000000000000000000000000e",
 "public_cdn_prefix":["s2","s1"],
 "http":"https://s2.cldisk.com/sv-w8/video/75/3a/d3/ea6c/sd.mp4?at_=1797165869062&ak_=16a6&ad_=5043",
 "objectid":"90000000000000000000000000000001","key":"9000000000000000000000000000000f",
 "status":"success"}
''';

/// 视频页 `mArg` 片段（结构照抄真机页面，只缩短附件）。
const String _cardsHtml = '''
<html><script>
var mArg = {"hiddenConfig":false,"isMirror":false,
 "attachments":[{"begins":0,"jobid":"9500000000000001","type":"video",
   "otherInfo":"nodeId_940000004-cpi_910000002-rt_d-ds_0-ff_1-be_0_0-vt_1-v_6-enc_fe43&courseId=930000001",
   "aid":"970000001","mid":"960000000000000000000001",
   "property":{"jobid":"9500000000000001","name":"面向对象.mp4","module":"insertvideo",
               "objectid":"90000000000000000000000000000001"}}],
 "coursename":"面向对象","defaults":{"reportUrl":"https://mooc1-api.chaoxing.com/mooc-ans/multimedia/log/a/910000002",
   "reportTimeInterval":60,"courseid":930000001,"clazzId":920000003,
   "knowledgeid":940000004,"cpi":910000002,"fid":"910000010",
   "state":0,"isFiled":0,"mtEnc":"mt"}};
</script></html>
''';

void main() {
  test('enc：真机请求逐字节验证（e233d98a…）', () {
    final String enc = VideoService.reportEnc(
      clazzId: '920000003',
      puid: '900000001',
      jobId: '9500000000000001',
      objectId: '90000000000000000000000000000001',
      playingTime: 0,
      duration: 2887,
      clipTime: '0_2887',
    );
    expect(enc, '15ca93c44581458c630316ca5f8bb1fc');
  });

  test('解析 ananas/status', () {
    final VideoStatus s = VideoService.parseStatus(_statusBody);
    expect(s.ok, isTrue);
    expect(s.duration, 2887);
    expect(s.dtoken, '90000000000000000000000000000002');
    expect(s.http, contains('sd.mp4?at_='));
    expect(s.filename, contains('示例视频.mp4'));
  });

  test('status 非 success → 错误', () {
    final VideoStatus s = VideoService.parseStatus('{"status":"fail"}');
    expect(s.ok, isFalse);
    expect(s.error, isNotNull);
  });

  test('解析 mArg：reportUrl / 间隔 / 附件 jobid+otherInfo', () {
    final VideoPageConfig c = VideoService.parsePageConfig(_cardsHtml);
    expect(c.error, isNull);
    expect(c.reportUrl, endsWith('/multimedia/log/a/910000002'));
    expect(c.reportTimeInterval, 60);
    expect(c.courseId, '930000001');
    expect(c.clazzId, '920000003');
    expect(c.isReview, isFalse);
    expect(c.attachments, hasLength(1));
    expect(c.videos, hasLength(1));

    final VideoAttachmentConfig a =
        c.attachmentOf('90000000000000000000000000000001')!;
    expect(a.jobId, '9500000000000001');
    // 服务端尾巴 `&courseId=…` 被拆掉，courseId 走独立参数
    expect(a.otherInfo, 'nodeId_940000004-cpi_910000002-rt_d-ds_0-ff_1-be_0_0-vt_1-v_6-enc_fe43');
    expect(a.isVideo, isTrue);
  });

  test('otherInfo 拆分：&courseId 进 extra', () {
    expect(
      VideoService.splitOtherInfoForTest('nodeId_1-cpi_2&courseId=930000001'),
      'nodeId_1-cpi_2',
    );
  });

  test('extractMarg 能跳过字符串里的花括号', () {
    final Map<String, Object?>? m = VideoService.extractMarg(
      'var mArg = {"name":"a}b{c","x":{"y":1}};',
    );
    expect(m, isNotNull);
    expect(m!['name'], 'a}b{c');
  });

  test('reportUri：路径带 dtoken，参数顺序与真机一致', () {
    final Uri uri = VideoService.reportUri(
      reportUrl: 'https://mooc1-api.chaoxing.com/mooc-ans/multimedia/log/a/910000002',
      dtoken: '90000000000000000000000000000002',
      otherInfo: 'nodeId_940000004-cpi_910000002',
      courseId: '930000001',
      clazzId: '920000003',
      objectId: '90000000000000000000000000000001',
      jobId: '9500000000000001',
      userId: '900000001',
      playingTime: '0',
      duration: 2887,
      clipTime: '0_2887',
      type: VideoReportType.pause,
      enc: '15ca93c44581458c630316ca5f8bb1fc',
    );
    expect(uri.path, endsWith('/log/a/910000002/90000000000000000000000000000002'));
    expect(uri.queryParameters.keys.take(3).toList(),
        <String>['otherInfo', 'courseId', 'playingTime']);
    expect(uri.queryParameters['akid'], 'null');
    expect(uri.queryParameters['isdrag'], '2');
    expect(uri.queryParameters['dtype'], 'Video');
    expect(uri.queryParameters['enc'], '15ca93c44581458c630316ca5f8bb1fc');
  });

  test('桥参数 CLIENT_OPEN_CHAPTER_VIDEO：直链/reportUrl/otherInfo 拆分', () {
    final VideoBridgeParam b = VideoBridgeParam.fromMap(<String, Object?>{
      'http': 'https://s2.cldisk.com/sv-w8/video/x/sd.mp4?at_=1&ak_=2&ad_=3',
      'duration': 2887,
      'reportUrl':
          'https://mooc1-api.chaoxing.com/mooc-ans/multimedia/log/a/910000002/90000000',
      'otherInfo':
          'nodeId_940000004-cpi_910000002-rt_d-enc_fe43&courseId=930000001',
      'objectId': '90000000000000000000000000000001',
      'jobid': '9500000000000001',
      'clazzId': '920000003',
      'rt': '0.9',
    });
    expect(b.ok, isTrue);
    expect(b.duration, 2887);
    expect(b.clazzId, '920000003');
    expect(b.courseId, '930000001');
    expect(b.otherInfo.contains('&'), isFalse);
    expect(b.reportUrl, endsWith('/log/a/910000002/90000000'));
    expect(b.reportTimeInterval, 60);
  });

  test('reportType 的数值就是 isdrag', () {
    expect(VideoReportType.playing.code, 0);
    expect(VideoReportType.drag.code, 1);
    expect(VideoReportType.pause.code, 2);
    expect(VideoReportType.start.code, 3);
    expect(VideoReportType.complete.code, 4);
  });
}
