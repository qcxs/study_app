import 'package:study_app/core/net/cx_ua.dart';

/// 学习通接口的公共请求头。
///
/// 统一收口接口请求头，避免各 API 手拼 `User-Agent / Referer / Accept-Language`
/// 或多套 UA 来源混用：
/// APK 原生接口默认 [CxUaScope.apk]，需要浏览器档的显式传 [CxUaScope.browser]。
class CxHeaders {
  CxHeaders._();

  static Map<String, String> api({
    String referer = 'https://mooc1-api.chaoxing.com/',
    CxUaScope scope = CxUaScope.apk,
    Map<String, String> extra = const <String, String>{},
  }) =>
      <String, String>{
        'User-Agent': CxUa.of(scope),
        'Referer': referer,
        'Accept-Language': 'zh_CN',
        ...extra,
      };
}
