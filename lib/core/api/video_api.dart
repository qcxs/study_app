import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/model/video.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';

export 'package:study_app/core/model/video.dart';

/// 桥 `CLIENT_OPEN_CHAPTER_VIDEO` 的入参（H5 视频页点播放时发上来的那份）。
///
/// 页面的 `index_wap.html` 已经把 `reportUrl` 拼好（含 `/<dtoken>`）、
/// `otherInfo` 也带了 `-rt_…-enc_…&courseId=…` 尾巴，所以拿到它就不用再
/// 请求 `knowledge/cards` / `ananas/status` 了。
@immutable
class VideoBridgeParam {
  const VideoBridgeParam({
    required this.http,
    this.reportUrl = '',
    this.courseId = '',
    this.clazzId = '',
    this.objectId = '',
    this.jobId = '',
    this.otherInfo = '',
    this.title = '',
    this.duration = 0,
    this.reportTimeInterval = 60,
    this.begins = 0,
    this.ends = 0,
    this.rt = 0.9,
  });

  final String http;
  final String reportUrl;
  final String courseId;
  final String clazzId;
  final String objectId;
  final String jobId;
  final String otherInfo;
  final String title;
  final int duration;
  final int reportTimeInterval;
  final int begins;
  final int ends;
  final double rt;

  bool get ok => http.isNotEmpty;

  factory VideoBridgeParam.fromMap(Map<String, Object?> m) {
    final ({String otherInfo, Map<String, String> extra}) oi =
        VideoService.splitOtherInfo(CxHttp.str(m['otherInfo']));
    final String courseId = CxHttp.str(m['courseId'] ?? m['courseid']).isNotEmpty
        ? CxHttp.str(m['courseId'] ?? m['courseid'])
        : (oi.extra['courseId'] ?? oi.extra['courseid'] ?? '');
    final int interval = CxHttp.intOf(m['reportTimeInterval']);
    final double rtRaw = m['rt'] is num
        ? (m['rt'] as num).toDouble()
        : double.tryParse(CxHttp.str(m['rt'])) ?? 0.9;
    return VideoBridgeParam(
      http: CxHttp.str(m['http'] ?? m['url']),
      reportUrl: CxHttp.str(m['reportUrl']),
      courseId: courseId,
      clazzId: CxHttp.str(m['clazzId'] ?? m['clazzid']),
      objectId: CxHttp.str(m['objectId'] ?? m['objectid']),
      jobId: CxHttp.str(m['jobid'] ?? m['jobId']),
      otherInfo: oi.otherInfo,
      title: CxHttp.str(m['videoTitle'] ?? m['name'] ?? m['title']),
      duration: CxHttp.intOf(m['duration']),
      reportTimeInterval: interval <= 0
          ? 60
          : (interval > 600 ? (interval / 1000).round() : interval),
      begins: CxHttp.intOf(m['vbegin'] ?? m['begins']),
      ends: CxHttp.intOf(m['vend'] ?? m['ends']),
      rt: rtRaw <= 0 ? 0.9 : rtRaw,
    );
  }
}

/// 视频接口（取流 + 上报）。
class VideoService {
  VideoService._();

  static const CxClient _client = CxClient();

  /// 这些接口（`ananas/status` / `knowledge/cards` / `multimedia/log`）都要
  /// 手机 App 档 UA（含 `(schild:)`）；桌面 UA 会 403。
  /// 统一由 [CxHeaders.api]（[CxUaScope.apk]）固定，不受全局 UA 影响。

  /// 上报签名盐（dex 常量，逐字节核对过）。
  static const String _salt = r'd_yHJ!$pdA~5';

  // ---------------------------------------------------------------- 取流

  static Uri statusUri(String objectId, {String k = ''}) => Uri.parse(
        'https://mooc1-api.chaoxing.com/ananas/status/$objectId'
        '?k=$k&flag=normal&ro=0&_dc=${DateTime.now().millisecondsSinceEpoch}',
      );

  /// 取视频元数据 / 直链。
  static Future<VideoStatus> fetchStatus(
    String objectId, {
    String k = '',
    TextGet? get,
    String? cookie,
  }) async {
    final CxResult r = await _client.text(
      statusUri(objectId, k: k),
      cookie: cookie,
      get: get,
    );
    if (!r.ok) {
      return VideoStatus(error: r.errorWith('视频状态接口没响应'));
    }
    return parseStatus(r.body!);
  }

  /// 解析 `ananas/status`（纯函数）。
  static VideoStatus parseStatus(String body) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) return const VideoStatus(error: '响应不是 JSON');
    final String status = CxHttp.str(json['status']);
    if (status != 'success') {
      return VideoStatus(error: '视频状态接口返回失败（$status）', status: status);
    }
    final List<String> lines = <String>[];
    final Object? md = json['httpmd'];
    if (md is List) {
      for (final Object? item in md) {
        if (item is Map) {
          final String u = CxHttp.str(item['url']);
          if (u.isNotEmpty) lines.add(u);
        }
      }
    }
    String http = CxHttp.str(json['http']);
    if (http.isEmpty && lines.isNotEmpty) http = lines.first;
    return VideoStatus(
      http: http,
      duration: CxHttp.intOf(json['duration']),
      dtoken: CxHttp.str(json['dtoken']),
      length: CxHttp.intOf(json['length']),
      filename: CxHttp.str(json['filename']),
      screenshot: CxHttp.str(json['screenshot']),
      status: status,
      httpLines: lines,
    );
  }

  // ------------------------------------------------------- 视频页配置

  static Uri cardsUri(CourseIdentity item, int knowledgeId, {int num = 0}) {
    final String cpi =
        item.personId.isNotEmpty ? item.personId : Account.instance.uid;
    return Uri.parse(
      'https://mooc1-api.chaoxing.com/knowledge/cards'
      '?clazzid=${item.clazzId}&courseid=${item.courseId}'
      '&knowledgeid=$knowledgeId&num=$num&isPhone=1&control=true'
      '&cpi=$cpi&pagestate=0&isMicroCourse=false',
    );
  }

  /// 拉视频页 HTML 并解析 `mArg`。
  static Future<VideoPageConfig> fetchPageConfig(
    CourseIdentity item,
    int knowledgeId, {
    TextGet? get,
    String? cookie,
  }) async {
    final CxResult r = await _client.text(
      cardsUri(item, knowledgeId),
      cookie: cookie,
      get: get,
    );
    if (!r.ok) {
      return VideoPageConfig(error: r.errorWith('视频页没响应'));
    }
    return parsePageConfig(r.body!);
  }

  /// 从 HTML 里抽 `mArg = {…}` 并解析（纯函数）。
  static VideoPageConfig parsePageConfig(String html) {
    final Map<String, Object?>? mArg = extractMarg(html);
    if (mArg == null) {
      return const VideoPageConfig(error: '页面里没找到 mArg 配置');
    }
    final Map<Object?, Object?> defaults = _map(mArg['defaults']);
    final List<VideoAttachmentConfig> list = <VideoAttachmentConfig>[];
    final Map<String, String> extra = <String, String>{};
    final Object? rawAttachments = mArg['attachments'];
    if (rawAttachments is List) {
      for (final Object? raw in rawAttachments) {
        final Map<Object?, Object?> att = _map(raw);
        if (att.isEmpty) continue;
        final Map<Object?, Object?> property = _map(att['property']);
        final String objectId =
            CxHttp.str(property['objectid'] ?? att['objectId'] ?? att['objectid']);
        if (objectId.isEmpty) continue;
        final ({String otherInfo, Map<String, String> extra}) oi =
            splitOtherInfo(CxHttp.str(att['otherInfo']));
        extra.addAll(oi.extra);
        list.add(VideoAttachmentConfig(
          objectId: objectId,
          jobId: CxHttp.str(att['jobid'] ?? property['jobid']),
          otherInfo: oi.otherInfo,
          aid: CxHttp.str(att['aid']),
          mid: CxHttp.str(att['mid']),
          begins: CxHttp.intOf(att['begins']),
          ends: CxHttp.intOf(att['ends']),
          type: CxHttp.str(att['type']),
          module: CxHttp.str(property['module']),
        ));
      }
    }
    final String defaultsCourseId = CxHttp.str(defaults['courseid']);
    return VideoPageConfig(
      reportUrl: CxHttp.str(defaults['reportUrl']),
      reportTimeInterval: _intervalSeconds(defaults['reportTimeInterval']),
      courseId: defaultsCourseId.isNotEmpty
          ? defaultsCourseId
          : (extra['courseId'] ?? extra['courseid'] ?? ''),
      clazzId: CxHttp.str(defaults['clazzId']),
      knowledgeId: CxHttp.str(defaults['knowledgeid']),
      cpi: CxHttp.str(defaults['cpi']),
      fid: CxHttp.str(defaults['fid'] ?? defaults['cFid']),
      state: CxHttp.intOf(defaults['state']),
      isFiled: CxHttp.intOf(defaults['isFiled'] ?? defaults['isfiled']),
      mtEnc: CxHttp.str(defaults['mtEnc']),
      attachments: list,
    );
  }

  /// 服务端的 `otherInfo` 会带尾巴：`nodeId_…-enc_…&courseId=930000011`。
  ///
  /// 原生/H5 都是**直接拼进 URL 不转义**，于是 `&courseId=` 变成了独立参数。
  /// 我们这里拆开：`otherInfo` 只留主体，其余 k=v 交给调用方（courseId）。
  static ({String otherInfo, Map<String, String> extra}) splitOtherInfo(String raw) {
    final Map<String, String> extra = <String, String>{};
    final int amp = raw.indexOf('&');
    if (amp < 0) return (otherInfo: raw, extra: extra);
    for (final String part in raw.substring(amp + 1).split('&')) {
      final int eq = part.indexOf('=');
      if (eq > 0) {
        extra[part.substring(0, eq)] = part.substring(eq + 1);
      }
    }
    return (otherInfo: raw.substring(0, amp), extra: extra);
  }

  @visibleForTesting
  static String splitOtherInfoForTest(String raw) => splitOtherInfo(raw).otherInfo;

  /// `reportTimeInterval` 服务端给的是秒；也兼容已经是毫秒的脏数据。
  static int _intervalSeconds(Object? v) {
    final int n = CxHttp.intOf(v);
    if (n <= 0) return 60;
    if (n > 600) return (n / 1000).round(); // 600ms 以下不可能，视为毫秒
    return n;
  }

  /// 在 HTML 里找 `mArg = {...}` / `$mArg = {...}` 并做括号配平提取。
  @visibleForTesting
  static Map<String, Object?>? extractMarg(String html) {
    final RegExp re = RegExp(r'\$?mArg\s*=\s*\{');
    for (final RegExpMatch m in re.allMatches(html)) {
      final int open = html.indexOf('{', m.start);
      if (open < 0) continue;
      final int? close = _matchBrace(html, open);
      if (close == null) continue;
      final String jsonText = html.substring(open, close + 1);
      try {
        final Object? decoded = jsonDecode(jsonText);
        if (decoded is Map) return decoded.cast<String, Object?>();
      } catch (_) {
        // 继续找下一处
      }
    }
    return null;
  }

  /// 从 `{` 开始找配平的 `}`（跳过字符串里的括号与转义）。
  static int? _matchBrace(String s, int open) {
    int depth = 0;
    bool inString = false;
    bool escape = false;
    for (int i = open; i < s.length; i++) {
      final String c = s[i];
      if (inString) {
        if (escape) {
          escape = false;
        } else if (c == r'\') {
          escape = true;
        } else if (c == '"') {
          inString = false;
        }
        continue;
      }
      if (c == '"') {
        inString = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return null;
  }

  static Map<Object?, Object?> _map(Object? v) {
    if (v is Map) return v;
    return <Object?, Object?>{};
  }

  // ------------------------------------------------------------ 上报

  /// 签名：`md5("[clazz][puid][jobid][objectId][progressMs][salt][durationMs][clipTime]")`。
  @visibleForTesting
  static String reportEnc({
    required String clazzId,
    required String puid,
    required String jobId,
    required String objectId,
    required int playingTime,
    required int duration,
    required String clipTime,
  }) {
    final String plain =
        '[$clazzId][$puid][$jobId][$objectId][${playingTime * 1000}]'
        '[$_salt][${duration * 1000}][$clipTime]';
    return crypto.md5.convert(utf8.encode(plain)).toString();
  }

  /// 拼上报 URL（纯函数，便于单测）。
  @visibleForTesting
  static Uri reportUri({
    required String reportUrl,
    required String dtoken,
    required String otherInfo,
    required String courseId,
    required String clazzId,
    required String objectId,
    required String jobId,
    required String userId,
    required String playingTime,
    required int duration,
    required String clipTime,
    required VideoReportType type,
    required String enc,
    double rt = 0.9,
  }) {
    final String path = dtoken.isEmpty ? reportUrl : '$reportUrl/$dtoken';
    final Map<String, String> q = <String, String>{
      'otherInfo': otherInfo,
      'courseId': courseId,
      'playingTime': playingTime,
      'duration': '$duration',
      'akid': 'null',
      'jobid': jobId,
      'clipTime': clipTime,
      'clazzId': clazzId,
      'objectId': objectId,
      'userid': userId,
      'isdrag': '${type.code}',
      'enc': enc,
      'rt': '$rt',
      'dtype': 'Video',
      'view': 'json',
    };
    return Uri.parse(path).replace(queryParameters: q);
  }

  /// 发一条进度上报。
  static Future<VideoReportResult> report({
    required VideoPageConfig config,
    required VideoAttachmentConfig attachment,
    required String objectId,
    required int progressSec,
    required int duration,
    required String clipTime,
    required VideoReportType type,
    String? playingTimeText,
    String dtoken = '',
    TextGet? get,
    String? cookie,
  }) async {
    if (config.reportUrl.isEmpty) {
      return const VideoReportResult(error: '没有 reportUrl（该视频不上报）');
    }
    if (config.isReview) {
      return const VideoReportResult(error: '复习模式：该视频不再上报');
    }
    final String uid = Account.instance.uid;
    final String enc = reportEnc(
      clazzId: config.clazzId,
      puid: uid,
      jobId: attachment.jobId,
      objectId: objectId,
      playingTime: progressSec,
      duration: duration,
      clipTime: clipTime,
    );
    final Uri uri = reportUri(
      reportUrl: config.reportUrl,
      dtoken: dtoken,
      otherInfo: attachment.otherInfo,
      courseId: config.courseId,
      clazzId: config.clazzId,
      objectId: objectId,
      jobId: attachment.jobId,
      userId: uid,
      playingTime: playingTimeText ?? '$progressSec',
      duration: duration,
      clipTime: clipTime,
      type: type,
      enc: enc,
    );
    final CxResult r = await _client.text(uri, cookie: cookie, get: get);
    if (!r.ok) {
      return VideoReportResult(error: r.errorWith('上报接口没响应'));
    }
    final Map<String, Object?>? json = CxHttp.asMap(r.body);
    if (json == null) return const VideoReportResult(error: '上报响应不是 JSON');
    final Object? passed = json['isPassed'] ?? json['passed'];
    return VideoReportResult(isPassed: passed is bool ? passed : null);
  }
}
