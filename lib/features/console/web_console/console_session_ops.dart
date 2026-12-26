import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/auth/cookie_codec.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/diag/bridge_log.dart';
import 'package:study_app/web/web_cookie_sync.dart';
import 'package:study_app/web/web_host.dart';

/// 网页控制台的 cookie / 会话编排（从 `WebConsoleState` 抽出的无 UI 部分）。
///
/// 职责：页内跨子域同步 cookie、加载完成后读 cookie 条数记日志、检测到登录态自动落盘并换 SSO。
/// 对话框、页面 reload 等仍由 `WebConsoleState` 负责。
class ConsoleSessionOps {
  ConsoleSessionOps({
    required this.host,
    required this.log,
    required this.currentUrl,
    required this.fallbackUrl,
    required this.injectAccountCookies,
    required this.isActive,
  });

  final WebHost host;
  final BridgeLog log;
  final String Function() currentUrl;
  final String Function() fallbackUrl;
  final bool injectAccountCookies;
  final bool Function() isActive;

  /// 最近一次对齐 cookie 的 host（页内换子域时用来判断要不要重新同步）。
  String _syncedHost = '';

  /// cookie 同步串行链：页内连续跳转时按顺序同步，不并发读/写。
  Future<void> _cookieSync = Future<void>.value();

  /// 首次加载 / 配置重放时已经直接同步过 cookie，登记当前 host，避免 URL 事件再同步一次。
  void markHostSynced(String url) {
    _syncedHost = Uri.tryParse(url)?.host ?? _syncedHost;
  }

  /// 页内跳到另一个超星子域时，按新 host 重新对齐一次 cookie。
  ///
  /// 打开页面的首次同步在 `WebConsoleState._applyConfigToHost` 里已经做过；这里处理后续跳转
  /// （比如 302 到别的子域、页内点链接换域名）。非超星站点不碰。
  void syncCookieForHost(String url) {
    final String hostName = Uri.tryParse(url)?.host ?? '';
    if (hostName.isEmpty || hostName == _syncedHost) return;
    _syncedHost = hostName;
    if (!injectAccountCookies || !WebCookieSync.isChaoxingHost(hostName)) return;
    _cookieSync = _cookieSync.then((_) async {
      if (!isActive()) return;
      try {
        await WebCookieSync.sync(host, url, Account.instance.cookie);
      } catch (e) {
        if (isActive()) {
          log.add(LogKind.warn, 'cookie', '页内切换 host 同步失败：$e');
        }
      }
    });
  }

  /// **登录后自动落盘**。
  ///
  /// 每次加载完成都看一眼 cookie：出现 `_uid=` 且与已保存的不同就自动保存，
  /// 用户登录完直接关页也不会丢登录态。
  /// （只写 App 自己的会话文件，不动 WebView 的 profile —— 那份由 WebView2 自己持久化。）
  Future<void> autoCaptureSession() async {
    final String url = currentUrl().isEmpty ? fallbackUrl() : currentUrl();
    if (url.isEmpty) return;
    try {
      final String cookie = CookieCodec.normalize(await host.readCookies(url));
      if (!cookie.contains('_uid=')) return;
      final String current = CookieCodec.normalize(Account.instance.cookie);
      final String curUid = Account.uidFromCookie(current);
      final String newUid = Account.uidFromCookie(cookie);
      // 同账号：合并（新值覆盖同名项）；换账号/新登录：整份替换（不能把旧号字段混进来）。
      final String expected = (current.isNotEmpty &&
              curUid.isNotEmpty &&
              curUid == newUid)
          ? CookieCodec.merge(current, cookie)
          : cookie;
      if (expected == current) return;
      final bool beforeLoggedIn = Account.instance.loggedIn;
      final String beforeUid = Account.instance.uid;
      await Account.instance.save(cookie);
      // 新登录 / 换号，或这个账号还没有签名凭据 → 顺手换一次 SSO。
      final bool accountChanged =
          !beforeLoggedIn || beforeUid != Account.instance.uid;
      if (accountChanged || !Account.instance.hasSsoCredential) {
        final SsoBootstrapResult sso = await refreshSsoCredential();
        log.add(LogKind.info, 'session',
            '登录态已自动保存：${Account.instance.describe()}；${sso.message}');
      } else {
        log.add(LogKind.info, 'session',
            '登录态已自动保存：${Account.instance.describe()}');
      }
    } catch (e) {
      log.add(LogKind.warn, 'session', '自动保存失败：$e');
    }
  }

  /// 加载完成后读一次 cookie 条数记进日志 —— 用来验证「cookie 通道是否真的通」，
  /// 也是排查「明明登录了但页面还是未登录」的第一条线索。
  Future<void> reportCookieCount() async {
    final String url = currentUrl().isEmpty ? fallbackUrl() : currentUrl();
    if (url.isEmpty) return;
    try {
      final String cookie = CookieCodec.normalize(await host.readCookies(url));
      final int n = cookie.isEmpty
          ? 0
          : cookie.split(';').where((String s) => s.contains('=')).length;
      log.add(LogKind.info, 'cookie', '$url → $n 条（含 HttpOnly）');
    } catch (e) {
      log.add(LogKind.warn, 'cookie', '读取失败：$e');
    }
  }
}
