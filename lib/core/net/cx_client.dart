import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/net/cx_headers.dart';
import 'package:study_app/core/net/cx_http.dart';
import 'package:study_app/core/net/cx_ua.dart';

/// 跟随 302 的页面请求（与 [CxHttp.getPage] 同签名，便于注入测试）。
typedef PageGet = Future<({String? body, Uri finalUri})> Function(
  Uri uri, {
  String? cookie,
  Map<String, String>? headers,
});

/// 一次接口请求的结果：把「未登录 / 空响应 / 网络错误」收成统一语义。
class CxResult {
  const CxResult({this.body, this.status = 0, this.error});

  final String? body;
  final int status;
  final String? error;

  bool get ok => error == null;

  /// 保留各接口原有文案：未登录原样返回，其它失败用调用方给的 [fallback]。
  String errorWith(String fallback) =>
      error == null ? '' : (error!.contains('未登录') ? error! : fallback);
}

/// 学习通接口的统一客户端。
///
/// 收口三件事：
///   1. cookie 默认取 [Account.instance.cookie]，未登录直接失败、不发请求；
///   2. headers 默认用 [CxHeaders.api]（APK 档 UA + Referer），可追加覆盖；
///   3. 空响应统一成 [CxResult.error]，各 API 只保留 URL 与纯解析。
class CxClient {
  const CxClient({
    this.referer = 'https://mooc1-api.chaoxing.com/',
    this.scope = CxUaScope.apk,
  });

  final String referer;
  final CxUaScope scope;

  Map<String, String> requestHeaders({Map<String, String>? extra}) =>
      CxHeaders.api(
        referer: referer,
        scope: scope,
        extra: extra ?? const <String, String>{},
      );

  /// GET 文本（JSON / HTML）。
  Future<CxResult> text(
    Uri uri, {
    String? cookie,
    Map<String, String>? headers,
    TextGet? get,
  }) async {
    final String ck = cookie ?? Account.instance.cookie;
    if (ck.trim().isEmpty) {
      return const CxResult(error: '未登录（没有 cookie）');
    }
    final String? body = await (get ?? CxHttp.get)(
      uri,
      cookie: ck,
      headers: requestHeaders(extra: headers),
    );
    if (body == null || body.trim().isEmpty) {
      return const CxResult(error: '接口没响应');
    }
    return CxResult(body: body, status: 200);
  }

  /// GET 文本 + 状态码（诊断用，body 即使非 200 也返回）。
  Future<CxResult> detailed(
    Uri uri, {
    String? cookie,
    Map<String, String>? headers,
  }) async {
    final String ck = cookie ?? Account.instance.cookie;
    if (ck.trim().isEmpty) {
      return const CxResult(error: '未登录（没有 cookie）');
    }
    final ({int status, String? body, String? error}) r =
        await CxHttp.getDetailed(
      uri,
      cookie: ck,
      headers: requestHeaders(extra: headers),
    );
    if (r.error != null) {
      return CxResult(status: r.status, error: r.error);
    }
    if (r.body == null || r.body!.trim().isEmpty) {
      return CxResult(status: r.status, error: '接口没响应');
    }
    return CxResult(body: r.body, status: r.status);
  }

  /// 跟随 302 的页面请求（课程入口要拿跳转后的 `enc/openc`）。
  Future<({String? body, Uri finalUri, String? error})> page(
    Uri uri, {
    String? cookie,
    Map<String, String>? headers,
    PageGet? get,
  }) async {
    final String ck = cookie ?? Account.instance.cookie;
    if (ck.trim().isEmpty) {
      return (body: null, finalUri: uri, error: '未登录（没有 cookie）');
    }
    final ({String? body, Uri finalUri}) r = await (get ?? CxHttp.getPage)(
      uri,
      cookie: ck,
      headers: requestHeaders(extra: headers),
    );
    if (r.body == null || r.body!.trim().isEmpty) {
      return (body: null, finalUri: r.finalUri, error: '接口没响应');
    }
    return (body: r.body, finalUri: r.finalUri, error: null);
  }
}
