import 'dart:developer' as developer;

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/net/cx_http.dart';
import 'package:study_app/core/api/notice_api.dart';
import 'package:study_app/debug/cx_control/cx_handler.dart';

/// 侦察类扩展：notices / http。
final List<CxHandlerEntry> cxProbeHandlers = <CxHandlerEntry>[
  CxHandlerEntry('notices', _onNotices),
  CxHandlerEntry('http', _onHttp),
];

/// `ext.cxapp.notices`：抓一次通知列表并回摘要。
Future<developer.ServiceExtensionResponse> _onNotices(
    Map<String, String> params) async {
  final NoticeResult r = await NoticeService.fetch();
  return cxJson(<String, Object?>{
    'ok': r.ok,
    'count': r.notices.length,
    'errorCode': r.errorCode,
    'error': r.error,
    'sample': r.notices
        .take(3)
        .map((NoticeItem n) => <String, Object?>{
              'id': n.id,
              'title': n.title,
              'sender': n.senderName,
              'read': n.read,
              'url': n.detailUrl,
            })
        .toList(),
  });
}

/// `ext.cxapp.http`：用当前登录态发一次 GET，回 body 片段（**只读侦察用**）。
///
/// 为什么要它：反编译能拿到接口路径，但**拿不到响应结构**；有了这个探针，
/// 静态清单 + 一条 vm_call 就能确认 JSON 形状，再写解析函数。
///
/// 参数：`path`（如 `phone/moocAnalysis/workList`，或完整 `url`）、`query`（`a=1&b=2`）、
/// `host`（默认 `https://mooc1-api.chaoxing.com`）、`take`（回多少字符，默认 1200）。
Future<developer.ServiceExtensionResponse> _onHttp(
    Map<String, String> params) async {
  final String raw = (params['url'] ?? '').trim();
  final String path = (params['path'] ?? '').trim();
  final String query = (params['query'] ?? '').trim();
  final String host = (params['host'] ?? 'https://mooc1-api.chaoxing.com').trim();
  final int take = int.tryParse((params['take'] ?? '').trim()) ?? 1200;
  String url;
  if (raw.isNotEmpty) {
    url = raw;
  } else if (path.isNotEmpty) {
    url = '$host/${path.startsWith('/') ? path.substring(1) : path}'
        '${query.isEmpty ? '' : '?$query'}';
  } else {
    return cxJson(<String, Object?>{'ok': false, 'error': '缺 path 或 url'});
  }
  final String? body = await CxHttp.get(
    Uri.parse(url),
    cookie: Account.instance.cookie,
    headers: <String, String>{'Referer': 'https://i.chaoxing.com/'},
  );
  String? head;
  if (body != null) {
    head = body.substring(0, body.length > take ? take : body.length);
  }
  return cxJson(<String, Object?>{
    'ok': body != null,
    'url': url,
    'len': body?.length ?? 0,
    'head': head,
  });
}
