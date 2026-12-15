import 'package:flutter/foundation.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';
import 'package:study_app/core/net/cx_ua.dart';

/// 一条站内通知（学习通「通知」）。
///
/// 接口：`notice.chaoxing.com/apis/notice/pullNoticeData_v2`
/// （规格来自 PC 端明文 `electron/out/notice/NoticeOut.js`：只要
/// `puid` + `token=cxxxt1993` + `_time`，没有签名）。
/// 字段名对齐 PC 端 `T_Notice` 表。
@immutable
class NoticeItem {
  const NoticeItem({
    required this.id,
    this.idCode = '',
    this.title = '',
    this.content = '',
    this.senderName = '',
    this.sendTime = 0,
    this.read = false,
    this.top = false,
    this.folderId = 0,
    this.countAll = 0,
    this.countRead = 0,
  });

  final String id;

  /// 打开详情页用（`https://notice.chaoxing.com/pc/notice/<idCode>/detail`）。
  final String idCode;

  final String title;

  /// 纯文本摘要（接口可能给 `rtf_content`，这里只取 `content`）。
  final String content;

  final String senderName;

  /// 发送时间（ms；接口给的是秒时自动 ×1000）。
  final int sendTime;

  final bool read;
  final bool top;
  final int folderId;

  /// 已读/总人数（通知类消息才有）。
  final int countAll;
  final int countRead;

  String get detailUrl => idCode.isEmpty
      ? ''
      : 'https://notice.chaoxing.com/pc/notice/$idCode/detail';

  /// 列表里显示的一行摘要（去 HTML 标签 + 截断）。
  String get summary {
    String s = content
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'&nbsp;'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.length > 120) s = '${s.substring(0, 120)}…';
    return s;
  }

  static const NoticeItem none = NoticeItem(id: '');
}

/// 通知列表的请求结果。
@immutable
class NoticeResult {
  const NoticeResult({
    this.notices = const <NoticeItem>[],
    this.error,
    this.errorCode = '',
    this.fetchedAt = 0,
  });

  final List<NoticeItem> notices;

  /// 失败原因（成功为 null）。
  final String? error;

  /// 服务端错误码（如 `803001`），便于诊断。
  final String errorCode;

  final int fetchedAt;

  bool get ok => error == null;

  bool get isEmpty => notices.isEmpty;

  static const NoticeResult empty = NoticeResult();
}

/// 通知接口。
///
/// ⚠ 可达性：`notice.chaoxing.com` 的 notice 接口可能返回
/// `{"result":0,"errorMsg":"请求出错[803001]"}`，或直接回「您的 ip 不被允许访问」。
/// UI 必须把这种状态如实显示出来，不要假装"没有新消息"。
class NoticeService {
  NoticeService._();

  /// 通知接口来自 PC 明文（不是 APK 原生），这里保持浏览器档 UA。
  static const CxClient _client = CxClient(
    scope: CxUaScope.browser,
    referer: 'https://notice.chaoxing.com/',
  );

  /// 最近一次抓取结果（调试探针用）。
  static NoticeResult? lastResult;

  static const String host = 'https://notice.chaoxing.com';
  static const String path = '/apis/notice/pullNoticeData_v2';

  /// 服务端要求的固定 token（PC 端硬编码 `cxxxt1993`，见 TokenUtil）。
  static const String token = 'cxxxt1993';

  static Uri listUri({
    required String puid,
    String lastId = '',
    String lastTime = '1',
    int pageSize = 20,
    int? nowMs,
  }) {
    final int ms = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return Uri.parse('$host$path'
        '?puid=$puid&lastId=$lastId&lastTime=$lastTime'
        '&pageSize=$pageSize&token=$token&_time=$ms');
  }

  /// 拉通知列表。`puid` 默认取登录态里的 `_uid`。
  static Future<NoticeResult> fetch({
    TextGet? get,
    String? cookie,
    String? puid,
    int pageSize = 20,
  }) async {
    final String ck = cookie ?? Account.instance.cookie;
    final String uid = (puid ?? Account.instance.uid).trim();
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (ck.trim().isEmpty) {
      return NoticeResult(error: '未登录（没有 cookie）', fetchedAt: now);
    }
    if (uid.isEmpty) {
      return NoticeResult(error: '拿不到 uid（cookie 里没有 _uid）', fetchedAt: now);
    }
    final CxResult r = await _client.text(
      listUri(puid: uid, pageSize: pageSize),
      cookie: ck,
      get: get,
    );
    if (!r.ok) {
      final NoticeResult failed = NoticeResult(
        error: r.errorWith('网络错误（接口无响应）'),
        fetchedAt: now,
      );
      lastResult = failed;
      return failed;
    }
    final NoticeResult parsed = parse(r.body!, fetchedAt: now);
    lastResult = parsed;
    return parsed;
  }

  /// 解析响应体（纯函数，便于单测）。
  static NoticeResult parse(String body, {int fetchedAt = 0}) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) {
      return NoticeResult(error: '响应不是 JSON', fetchedAt: fetchedAt);
    }
    final int result = CxHttp.intOf(json['result']);
    if (result != 1) {
      final String msg = CxHttp.str(json['errorMsg']);
      final RegExpMatch? m = RegExp(r'\[(\d+)\]').firstMatch(msg);
      return NoticeResult(
        error: msg.isEmpty ? '接口返回失败（result≠1）' : msg,
        errorCode: m?.group(1) ?? '',
        fetchedAt: fetchedAt,
      );
    }

    final Object? raw = json['data'];
    final List<Object?> list = raw is List
        ? raw
        : (raw is Map && raw['list'] is List ? raw['list']! as List : <Object?>[]);

    final List<NoticeItem> items = <NoticeItem>[];
    for (final Object? e in list) {
      if (e is! Map) continue;
      final NoticeItem item = parseItem(e.cast<Object?, Object?>());
      if (item.id.isNotEmpty) items.add(item);
    }
    return NoticeResult(notices: items, fetchedAt: fetchedAt);
  }

  /// 单条解析（字段名来自 PC 的 `T_Notice` 表）。
  @visibleForTesting
  static NoticeItem parseItem(Map<Object?, Object?> m) {
    String pick(List<String> keys) {
      for (final String k in keys) {
        final String v = CxHttp.str(m[k]);
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    int timeOf(List<String> keys) {
      for (final String k in keys) {
        final int v = CxHttp.intOf(m[k]);
        if (v > 0) return v < 100000000000 ? v * 1000 : v;
      }
      return 0;
    }

    return NoticeItem(
      id: pick(<String>['id', 'noticeId']),
      idCode: pick(<String>['idCode', 'code']),
      title: pick(<String>['title', 'subject']),
      content: pick(<String>['content', 'rtf_content', 'text']),
      senderName: pick(<String>['createrName', 'sendName', 'senderName']),
      sendTime: timeOf(<String>['sendTime', 'createTime', 'insertTime', 'updateTime']),
      read: CxHttp.boolOf(m['isread'] ?? m['isRead'] ?? m['read']),
      top: CxHttp.boolOf(m['top']),
      folderId: CxHttp.intOf(m['folderId']),
      countAll: CxHttp.intOf(m['count_all']),
      countRead: CxHttp.intOf(m['count_read']),
    );
  }
}