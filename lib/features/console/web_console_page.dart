import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:study_app/app/app_navigator.dart';
import 'package:study_app/bridge/bridge_assets.dart';
import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/bridge_handlers.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/auth/cookie_codec.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/settings/host_config.dart';
import 'package:study_app/core/sign/sign_location.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/features/account/cookie_login_dialog.dart';
import 'package:study_app/features/sign/location_library_sheet.dart';
import 'package:study_app/features/sign/scan_code_dialog.dart';
import 'package:study_app/features/sign/sign_photo_picker.dart';
import 'package:study_app/features/console/bridge_test_page.dart';
import 'package:study_app/features/console/favorites.dart';
import 'package:study_app/features/console/history.dart';
import 'package:study_app/inject/user_scripts.dart';
import 'package:study_app/diag/bridge_log.dart';
import 'package:study_app/features/console/web_console/console_bookmarks_sheet.dart';
import 'package:study_app/features/console/web_console/console_advice.dart';
import 'package:study_app/features/console/web_console/console_dialogs.dart';
import 'package:study_app/features/console/web_console/console_format.dart';
import 'package:study_app/features/console/web_console/console_info_sheet.dart';
import 'package:study_app/features/console/web_console/console_log_sheet.dart';
import 'package:study_app/features/console/web_console/console_url_dialog.dart';
import 'package:study_app/features/console/web_console/console_widgets.dart';
import 'package:study_app/web/active_web_hosts.dart';
import 'package:study_app/web/web_cookie_sync.dart';
import 'package:study_app/web/web_host.dart';

/// 通用网页控制台。
///
/// 布局：
///   * **标题即地址**：默认只显示页面标题 + 域名；点标题打开 URL 输入框 ——
///     地址栏不常驻，WebView 多出约 56px 高度。
///   * **状态收进「信息」按钮**：桥注入/请求数/探针结论/UA 档位/自检结果/日志，
///     全部在信息面板里，顶栏只留必要按钮。
///   * **动作按宽度折叠**：宽度够就外露图标，不够自动收进「更多」。
///   * **收藏**：收藏项自带 UA 策略，切换收藏时 UA 一起切。
///
/// **本页 UA 在打开时固定**：换档位只影响下一个打开的页面 —— UA 与链接是一对，
/// 单独换 UA 拿到的是错端的页面（详见 `core/cx_target.dart`）。
class WebConsolePage extends StatefulWidget {
  const WebConsolePage({
    super.key,
    this.title = '学习通',
    this.initialUrl,
    this.initialCookies = '',
    this.uaPolicy = UaPolicy.follow,
    this.userAgentOverride,
    this.extraActions = const <Widget>[],
    this.embedded = false,
    this.showBookmarks = true,
    this.hostOverride,
    this.onNotification,
    this.popOnThirdLogin = false,
    this.clearCookiesOnStart = false,
    this.injectAccountCookies = true,
  });

  /// APK 原生页面：**固定手机 App UA**，不随档位变化。
  ///
  /// PC 客户端是纯网页壳，能复刻的原生行为只在 APK；课程 / 章节 / 视频这类
  /// 只能按 APK 形态取的页面统一走这个工厂。
  factory WebConsolePage.apk({
    Key? key,
    String title = '学习通',
    String? initialUrl,
    List<Widget> extraActions = const <Widget>[],
    WebHost? hostOverride,
    void Function(String name, Map<String, Object?> payload)? onNotification,
  }) {
    return WebConsolePage(
      key: key,
      title: title,
      initialUrl: initialUrl,
      userAgentOverride: AppSettings.instance.buildMobileAppUa(),
      extraActions: extraActions,
      hostOverride: hostOverride,
      onNotification: onNotification,
    );
  }

  /// 顶栏标题（页面标题拿到之前显示它）。
  final String title;

  /// 打开时加载的地址；为空则用 [HostConfig] 的默认 URL。
  final String? initialUrl;

  /// 首次加载前写入 WebView 的 cookie（只写一次）。
  ///
  /// 原生登录触发的 `tocheckmessage` 验证页需要同一会话的 `JSESSIONID/route`；
  /// 为空时行为与以前完全一致（用当前登录态 / HostConfig 的 cookie）。
  final String initialCookies;

  /// 页面级 UA 策略（收藏项可覆盖）。
  final UaPolicy uaPolicy;

  /// 强制 UA（最高优先级）。分端入口由 `app/open_page.dart` 的
  /// `openCxTarget` 按当前档位算好传进来。
  final String? userAgentOverride;

  /// 追加到顶栏的按钮（例如登录页的「读取登录态」）。
  final List<Widget> extraActions;

  /// 内嵌在 tab 里（不显示返回箭头）。
  final bool embedded;

  /// 是否显示收藏入口（网页 tab 用）。
  final bool showBookmarks;

  /// 测试注入的宿主（避免真 WebView）。
  final WebHost? hostOverride;

  /// `CLIENT_*` 通知的页面级旁路（例：章节页接 `CLIENT_OPEN_CHAPTER_VIDEO`）。
  final void Function(String name, Map<String, Object?> payload)? onNotification;

  /// 页面发 `CLIENT_THIRD_LOGIN`（安全验证完成）后，是否自动关闭本页。
  ///
  /// 登录页 / 安全验证页用 true：桥会先保存 cookie + 换 SSO，再 pop(true)。
  final bool popOnThirdLogin;

  /// 首次加载前清空 WebView 的全部 cookie（登录页必须无状态）。
  ///
  /// 登录页不能复用上一次的登录态：否则用户还没登录，宿主就可能把旧 cookie
  /// 当成新登录保存。
  final bool clearCookiesOnStart;

  /// 是否把 `Account.instance.cookie` 注入本页。
  ///
  /// 登录页 / 安全验证页设为 false：它们只使用自己的 `initialCookies`，
  /// 避免把当前账号的 `_uid/vc3` 混进新登录会话。
  final bool injectAccountCookies;

  @override
  State<WebConsolePage> createState() => WebConsoleState();
}

class WebConsoleState extends State<WebConsolePage> {
  final HostConfig _config = HostConfig.defaults();
  final BridgeLog _log = BridgeLog();

  late final BridgeDispatcher _dispatcher;
  late final BridgeContext _ctx;
  late final WebHost _host;

  String _currentUrl = '';
  String _pageTitle = '';
  double _progress = 0;
  String? _error;
  String _lastSelfTest = '';
  Map<String, Object?> _selfTest = <String, Object?>{};

  /// 页面已经要求退出一层（`CLIENT_EXIT_LEVEL`）：防止连发时把上一层的页面也 pop 掉。
  bool _exiting = false;

  /// 本页实际 UA（**打开时定一次**，不随设置热切换）。
  late String _ua;

  /// 上次注入的用户脚本指纹（id 排序后拼接），用来判断设置里开关变没变。
  String _injectSignature = '';

  /// `initialCookies` 是否已经写入过宿主（只写第一次加载）。
  bool _initialCookiesApplied = false;

  /// 最近一次对齐 cookie 的 host（页内换子域时用来判断要不要重新同步）。
  String _syncedHost = '';

  /// cookie 同步串行链：页内连续跳转时按顺序同步，不并发读/写。
  Future<void> _cookieSync = Future<void>.value();

  /// 收藏项带来的策略覆盖。
  UaPolicy? _policyOverride;

  /// 页面要求的分段切换（`CLIENT_SEGMENT_CONTROL`），空 = 不显示。
  List<({String title, String option})> _segments =
      const <({String title, String option})>[];

  /// 当前选中的分段下标。
  int _segmentIndex = 0;

  /// 页面智能提示 + 网页位置读取（扫描 / 去重 / 关闭记忆都在控制器里）。
  late final ConsoleAdviceController _adviceCtl;

  UaPolicy get _effectivePolicy => _policyOverride ?? widget.uaPolicy;

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------
  String _resolvePolicyUa() {
    final String? override = widget.userAgentOverride;
    if (override != null && override.isNotEmpty) return override;
    final AppSettings s = AppSettings.instance;
    return UaPresets.resolveForPolicy(
      policy: _effectivePolicy,
      mode: s.uaMode,
      presetId: s.uaPresetId,
      uniqueId: s.uniqueId,
      followUa: s.resolveUserAgent(),
      pcVersion: s.pcVersionForUa,
      apkVersion: s.apkVersionForUa,
      agentCodeOverride: s.agentCodeOverride,
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null && widget.initialUrl!.isNotEmpty) {
      _config.url = widget.initialUrl!;
    }
    _ua = _resolvePolicyUa();

    final AppSettings settings = AppSettings.instance;
    settings.addListener(_onSettingsChanged);

    _dispatcher = BridgeDispatcher(log: _log, configProvider: () => _config);
    registerBuiltinHandlers(_dispatcher);

    _ctx = BridgeContext(
      config: _config,
      log: _log,
      toast: _toast,
      openUrl: _openUrlFromPage,
      openPage: _openInNewPage,
      goHome: _goHome,
      openLog: _openLog,
      confirmAction: _confirmAction,
      exitHost: _exitHost,
      onNotification: widget.onNotification,
      onLoginComplete: widget.popOnThirdLogin ? _completeThirdLogin : null,
      onSegmentControl: _applySegmentControl,
      pickSignPhoto: () => pickSignPhotoInteractive(
        context: context,
        configuredPath: AppSettings.instance.signPhotoPath,
      ),
      pickSignLocation: () async {
        if (!mounted) return null;
        final SignLocation? loc = await showSignLocationPicker(
          context,
          readPageLocation: _readPageLocation,
        );
        return loc?.toBridgePayload();
      },
      pickFacePhoto: () => pickSignPhotoInteractive(
        context: context,
        title: '上传人脸照片',
        hint: '必须选择包含清晰人脸的照片（服务端会做 1:1 比对，纯风景/截图会被拒）。',
        preferFrontCamera: true,
      ),
      readScanCode: () async {
        if (!mounted) return null;
        return showSignScanCodeDialog(context);
      },
    );

    _host = widget.hostOverride ??
        createWebHost(
          onMessage: _onHostMessage,
          onUrl: _onUrlChanged,
          onProgress: _onProgress,
          onError: (String message) => _log.add(LogKind.error, 'web', message),
          onScheme: (String url) => _log.add(LogKind.warn, 'scheme', url),
        );

    // 登记为活动宿主：App 级的 cookie 读写（读登录态、切号重写）从活动宿主取，
    // 不再由页面往 `Account` 上挂单槽钩子 —— 多页叠加时 pop 顶层不会把底层页
    // 的通道一起清掉。
    ActiveWebHosts.add(_host);

    _adviceCtl = ConsoleAdviceController(
      host: _host,
      log: _log,
      currentUrl: () => _currentUrl,
      fallbackUrl: () => _config.url,
      userAgent: () => _ua,
      isMounted: () => mounted,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );

    _log.add(LogKind.info, 'backend', webHostBackendName);
    _bootstrap();
  }

  @override
  void dispose() {
    _adviceCtl.dispose();
    AppSettings.instance.removeListener(_onSettingsChanged);
    ActiveWebHosts.remove(_host);
    _host.dispose();
    _log.dispose();
    super.dispose();
  }

  void _onUrlChanged(String url) {
    if (!mounted) return;
    // 注意：**不能在这里清分段切换**。WebView2 的 url 事件有时比页面脚本还晚到，
    // 清了会把刚收到的 CLIENT_SEGMENT_CONTROL 抹掉（"有时候没有"就是这个）。
    // 真正换文档由 [_onProgress] 的加载态负责清。
    setState(() => _currentUrl = url);
    // 不依赖 onProgress：页面自己跳转 / 进度卡在 0.9x 时也要能识别。
    _adviceCtl.scheduleScans();
    _syncCookieForHost(url);
  }

  /// 页内跳到另一个超星子域时，按新 host 重新对齐一次 cookie。
  ///
  /// 打开页面的首次同步在 [_applyConfigToHost] 里已经做过；这里处理后续跳转
  /// （比如 302 到别的子域、页内点链接换域名）。非超星站点不碰。
  void _syncCookieForHost(String url) {
    final String host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty || host == _syncedHost) return;
    _syncedHost = host;
    if (!widget.injectAccountCookies || !WebCookieSync.isChaoxingHost(host)) return;
    _cookieSync = _cookieSync.then((_) async {
      if (!mounted) return;
      try {
        await WebCookieSync.sync(_host, url, Account.instance.cookie);
      } catch (e) {
        if (mounted) _log.add(LogKind.warn, 'cookie', '页内切换 host 同步失败：$e');
      }
    });
  }

  /// 顶栏分段切换（`CLIENT_SEGMENT_CONTROL`，作业/考试这类）。
  ///
  /// 有些页面（`mooc-ans/work/task-list`）自己就画了「作业/考试」（`div.top-div`），
  /// 这时再画原生控件就会**重复显示**；所以先问页面一句，自带就不画。
  Future<void> _applySegmentControl(
    List<({String title, String option})> segments,
    int defaultIndex,
  ) async {
    if (!mounted || segments.isEmpty) return;
    final bool pageHasOwn = await _pageHasOwnSegmentSwitch(segments);
    if (!mounted) return;
    if (pageHasOwn) {
      _log.add(LogKind.info, 'segment', '页面自带切换，跳过原生控件');
      setState(() {
        _segments = const <({String title, String option})>[];
        _segmentIndex = 0;
      });
      return;
    }
    setState(() {
      _segments = segments;
      _segmentIndex = defaultIndex.clamp(0, segments.length - 1);
    });
  }

  /// 页面里是否已经有同一组文字的可见切换条（有就别叠原生控件）。
  Future<bool> _pageHasOwnSegmentSwitch(
    List<({String title, String option})> segments,
  ) async {
    final String titles = jsonEncode(
      <String>[for (final ({String title, String option}) s in segments) s.title],
    );
    final String js = '''
(function (titles) {
  var norm = function (s) { return (s || '').replace(/\\s+/g, '').trim(); };
  var want = titles.map(norm).join('');
  var all = document.querySelectorAll('div,ul,li,span');
  for (var i = 0; i < all.length; i++) {
    var e = all[i];
    if (e.children.length > 8) continue;
    if (norm(e.innerText) !== want) continue;
    var r = e.getBoundingClientRect();
    var cs = getComputedStyle(e);
    if (cs.display === 'none' || cs.visibility === 'hidden') continue;
    if (r.height > 0 && r.height < 80 && r.width < 640) return '1';
  }
  return '0';
})($titles)
''';
    try {
      return unwrapJsString(await _host.runJsResult(js)).trim() == '1';
    } catch (_) {
      return false;
    }
  }

  /// 选中某个分段：执行页面给的 option（APK 里就是 `evaluateJavascript(option)`）。
  Future<void> _selectSegment(int index) async {
    if (index < 0 || index >= _segments.length) return;
    setState(() => _segmentIndex = index);
    final String js = _segments[index].option.trim();
    if (js.isEmpty) return;
    try {
      await _host.runJs(js);
      _log.add(LogKind.info, 'segment', '${_segments[index].title} → $js');
    } catch (e) {
      _log.add(LogKind.error, 'segment', '$e');
    }
  }

  void _onProgress(double value) {
    if (!mounted) return;
    setState(() {
      _progress = value;
      // 新文档开始加载：上一页的分段切换 / 智能提示作废（页面需要会重新发通知）。
      // 放在加载态而不是 url 事件里，是为了不被"晚到的 url 事件"误清。
      if (value < 1 && _segments.isNotEmpty) {
        _segments = const <({String title, String option})>[];
        _segmentIndex = 0;
      }
      if (value < 1) _adviceCtl.clearOnLoadStart();
    });
    if (value >= 0.99) {
      _readPageTitle();
      _recordHistory();
      _reportCookieCount();
      _autoCaptureSession();
      _adviceCtl.scheduleScans();
    }
  }

  /// 从当前网页读位置（委托给提示控制器；位置库/位置签到共用）。
  Future<PageLocationData?> _readPageLocation() => _adviceCtl.readPageLocation();

  /// **登录后自动落盘**。
  ///
  /// 每次加载完成都看一眼 cookie：出现 `_uid=` 且与已保存的不同就自动保存，
  /// 用户登录完直接关页也不会丢登录态。
  /// （只写 App 自己的会话文件，不动 WebView 的 profile —— 那份由 WebView2 自己持久化。）
  Future<void> _autoCaptureSession() async {
    final String url = _currentUrl.isEmpty ? _config.url : _currentUrl;
    if (url.isEmpty) return;
    try {
      final String cookie = CookieCodec.normalize(await _host.readCookies(url));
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
        _log.add(LogKind.info, 'session',
            '登录态已自动保存：${Account.instance.describe()}；${sso.message}');
      } else {
        _log.add(LogKind.info, 'session',
            '登录态已自动保存：${Account.instance.describe()}');
      }
    } catch (e) {
      _log.add(LogKind.warn, 'session', '自动保存失败：$e');
    }
  }

  /// 加载完成后读一次 cookie 条数记进日志 —— 用来验证「cookie 通道是否真的通」，
  /// 也是排查「明明登录了但页面还是未登录」的第一条线索。
  Future<void> _reportCookieCount() async {
    final String url = _currentUrl.isEmpty ? _config.url : _currentUrl;
    if (url.isEmpty) return;
    try {
      final String cookie = CookieCodec.normalize(await _host.readCookies(url));
      final int n = cookie.isEmpty
          ? 0
          : cookie.split(';').where((String s) => s.contains('=')).length;
      _log.add(LogKind.info, 'cookie', '$url → $n 条（含 HttpOnly）');
    } catch (e) {
      _log.add(LogKind.warn, 'cookie', '读取失败：$e');
    }
  }

  /// `CLIENT_THIRD_LOGIN` 完成：保存/换 SSO 由桥做，这里只负责关闭页面。
  Future<void> _completeThirdLogin() async {
    if (!mounted) return;
    _log.add(LogKind.info, 'login', '安全验证完成，关闭页面');
    final NavigatorState nav = Navigator.of(context);
    if (nav.canPop()) nav.pop(true);
  }

  /// 页面要求「退出一层容器」（`CLIENT_EXIT_LEVEL` / `host.exit`）。
  ///
  /// 两条硬约束：
  ///   1. **不静默关闭**：先弹确认框（把页面给的 message 显示出来），用户确认才关 ——
  ///      考试页在锁考 / 停考 / 多端登录时正是发这条，静默关会让人以为"过完验证码就退出"；
  ///   2. **关的是自己**：官方页面存在「先 `CLIENT_OPEN_URL` 开新页（申诉/终端解锁），
  ///      500ms 后再关旧页」的用法，直接 `pop()` 会关掉栈顶的新页。
  Future<void> _exitHost(String message) async {
    if (!mounted || _exiting) return;
    _exiting = true;
    final String reason = message.trim();
    final bool ok = await _confirmAction(
      '退出当前页面？',
      reason.isEmpty ? '网页请求关闭当前页面。' : '网页请求关闭当前页面：\n$reason',
    );
    if (!mounted) return;
    if (!ok) {
      _exiting = false;
      _log.add(LogKind.info, 'host.exit', '用户取消退出');
      return;
    }
    final NavigatorState nav = Navigator.of(context);
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      _log.add(LogKind.warn, 'host.exit', '网页请求退出宿主 → 只关闭本页（上面还有新页）');
      nav.removeRoute(route);
      return;
    }
    if (!nav.canPop()) {
      _exiting = false;
      _log.add(LogKind.warn, 'host.exit', '网页请求退出宿主（已忽略：本页在最底层）');
      return;
    }
    _log.add(LogKind.warn, 'host.exit', '网页请求退出宿主 → 关闭本页');
    nav.maybePop();
  }

  /// 破坏性动作的二次确认（退出页面 / 退出登录）。
  Future<bool> _confirmAction(String title, String message) async {
    if (!mounted) return false;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// 页面要求回首页（`CLIENT_BACK_HOME` / `CLIENT_GOTO_HOME_TAB`）：
  /// 把所有压在上面的网页容器关掉，回到 App 根页面。
  void _goHome() {
    if (!mounted) return;
    _log.add(LogKind.info, 'host.goHome', '网页请求回首页');
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  /// 设置变化：**只同步用户脚本**。
  ///
  /// UA 不热切换 —— UA 与链接是一对，单独换 UA 会拿到错端的页面。
  /// 设置里改档位后，下一个打开的页面才按新档走（见 `core/cx_target.dart`）。
  void _onSettingsChanged() {
    if (!mounted) return;
    _syncInjectScripts();
  }

  /// 设置页里的用户脚本开关变了 → 重拼注入脚本。
  ///
  /// `setInitScript` 会**立刻求值一次**（见 `WebHost.setInitScript`），
  /// 所以脚本本身幂等的话，当前页当场生效，不必重载。
  void _syncInjectScripts() {
    final String next = injectSignatureOf(UserScripts.enabledNow());
    if (next == _injectSignature) return;
    _injectSignature = next;
    _reapplyInitScript();
  }

  Future<void> _reapplyInitScript() async {
    final String shim = await BridgeAssets.load();
    if (!mounted) return;
    await _applyConfigToHost(shim);
    _log.add(
      LogKind.info,
      'inject',
      '用户脚本已更新（当场注入）：${UserScripts.describe(UserScripts.enabledNow())}',
    );
  }

  // ---------------------------------------------------------------------------
  // 注入 / 导航
  // ---------------------------------------------------------------------------
  Future<void> _bootstrap() async {
    final String shim = await BridgeAssets.load();
    if (widget.clearCookiesOnStart) {
      await _host.clearCookies();
      _log.add(LogKind.info, 'cookie', '启动时已清空 WebView cookie（无状态页）');
      if (!mounted) return;
    }
    await _applyConfigToHost(shim);
    if (!mounted) return;
    _log.add(
      LogKind.info,
      'inject',
      '用户脚本：${UserScripts.describe(UserScripts.enabledNow())}',
    );
    if (_config.autoInjectOnStart) await _loadUrl(_config.url);
  }

  String _buildInitScript(String shim, String userScripts) =>
      'window.__CX_SHELL_CONFIG__ = ${jsonEncode(_config.toJsConfig())};\n'
      '/* --- cx_bridge.js --- */\n$shim\n'
      '/* --- user scripts（assets/inject）--- */\n$userScripts\n';

  Future<void> _applyConfigToHost(String shim) async {
    _config.userAgent = _ua;
    await _host.setUserAgent(_ua);
    final Set<String> enabled = UserScripts.enabledNow();
    _injectSignature = injectSignatureOf(enabled);
    final String userScripts = await UserScripts.compose(
      url: _config.url.isEmpty ? _currentUrl : _config.url,
      enabledIds: enabled,
    );
    await _host.setInitScript(_buildInitScript(shim, userScripts));
    final bool firstInitial =
        widget.initialCookies.isNotEmpty && !_initialCookiesApplied;
    if (firstInitial) _initialCookiesApplied = true;
    final String cookie;
    if (firstInitial) {
      cookie = widget.initialCookies;
    } else if (!widget.injectAccountCookies) {
      cookie = '';
    } else {
      cookie = Account.instance.cookie.isNotEmpty
          ? Account.instance.cookie
          : _config.cookie;
    }
    // 本次页面要注入 cookie：按 host 同步（身份不一致/有重复项先清超星各域，
    // 再只写父域一份）；`injectAccountCookies=false` 且无 initialCookies
    // （登录页，clearCookiesOnStart）完全不碰。
    if (firstInitial || widget.injectAccountCookies) {
      _syncedHost = Uri.tryParse(_config.url)?.host ?? _syncedHost;
      await WebCookieSync.sync(_host, _config.url, cookie);
    }
  }

  Future<void> _loadUrl(String url) async {
    final String target = url.trim();
    if (target.isEmpty) return;
    // 内置桥测试页：伪地址，走 loadHtml（不联网）
    if (target == kBridgeTestUrl) {
      setState(() {
        _config.url = target;
        _currentUrl = target;
        _pageTitle = '桥测试页';
        _error = null;
        _progress = 0;
      });
      await _host.loadHtml(bridgeTestHtml(), baseUrl: 'https://cx.local/');
      _log.add(LogKind.info, 'load', '内置桥测试页（loadData）');
      return;
    }
    if (!target.startsWith('http://') && !target.startsWith('https://')) {
      _log.add(LogKind.warn, 'load', '非法 URL：$target');
      _toast('只支持 http(s) 地址，或内置的 $kBridgeTestUrl');
      return;
    }
    _config.url = target;
    setState(() {
      _error = null;
      _progress = 0;
      _pageTitle = '';
    });
    try {
      await _host.load(target);
      _log.add(LogKind.info, 'load', target);
      // onProgress 可能停在 0.9x；load 之后按时间补扫智能提示。
      _adviceCtl.scheduleScans();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
      _log.add(LogKind.error, 'load', '$e');
    }
  }

  Future<void> _reloadPage() async {
    try {
      await _host.reload();
      _log.add(LogKind.info, 'reload', '');
    } catch (e) {
      _log.add(LogKind.error, 'reload', '$e');
    }
  }

  Future<void> _readPageTitle() async {
    try {
      final String raw = await _host.runJsResult('document.title');
      final String title = unwrapJsString(raw).trim();
      if (!mounted || title.isEmpty || title == _pageTitle) return;
      setState(() => _pageTitle = title);
      await _recordHistory();
    } catch (_) {
      // 标题只是显示用，失败不影响功能
    }
  }

  /// 记一条浏览历史。只在 http/https 记；同一个 URL 去重（再访只更新时间/标题）。
  ///
  /// 同时记下「这一页是用哪一端打开的」：移动端 App UA 里带 `com.chaoxing.mobile/ChaoXingStudy`，
  /// 其它算 PC 端。历史重开时优先按这个端取 UA（跨端重开同一地址会拿到错端的页面）。
  Future<void> _recordHistory() async {
    final String url = _currentUrl;
    if (!WebHistory.isRecordable(url)) return;
    final String surface =
        _ua.contains('com.chaoxing.mobile/ChaoXingStudy') ? 'mobile' : 'pc';
    await WebHistory.record(url: url, title: _pageTitle, surface: surface);
  }

  // 滚轮/触摸由 flutter_inappwebview 的 platform view 直接转发给 WebView2。

  // ---------------------------------------------------------------------------
  // JS -> Dart
  // ---------------------------------------------------------------------------
  Future<void> _onHostMessage(String raw) async {
    if (raw.isEmpty) return;
    String? notifyName;
    try {
      final Object? peek = jsonDecode(raw);
      if (peek is Map<String, dynamic>) {
        final String op = '${peek['op'] ?? ''}';
        final Object? args = peek['args'];
        if (op == 'bridge.notification' && args is Map<String, dynamic>) {
          notifyName = args['name'] as String?;
        } else if ((op == 'bridge.androidjsbridge.postNotification' ||
                op == 'bridge.jsBridge.postNotification') &&
            args is Map<String, dynamic>) {
          // 页面自带的 CXJSBridge 在 android 分支直接走这条；args 是 [name, json]
          final Object? list = args['args'];
          if (list is List && list.isNotEmpty) notifyName = '${list[0]}';
        }
      }
    } catch (_) {
      // 非 JSON 交给 dispatcher 报错
    }

    if (notifyName == 'CLIENT_USER_LOCATION' && mounted) {
      // 页面请求定位时只记日志；「位置库」入口常驻在更多菜单里。
      _log.add(LogKind.info, 'location.request', '网页请求定位');
    }

    final String? reply = await _dispatcher.handleRaw(raw, _ctx);
    if (reply == null) return;

    Object? triggerPayload = const <String, Object?>{'ok': true};
    if (reply.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(reply);
        if (decoded is Map && decoded['data'] != null) {
          triggerPayload = decoded['data'];
        }
      } catch (_) {
        // 非 JSON 就退回 {ok:true}
      }
    }

    await _host.runJs('window.__CX_SHELL_RESOLVE($reply);');
    if (notifyName != null && notifyName.isNotEmpty) {
      await _host.runJs(
        'window.__CX_SHELL_TRIGGER(${jsonEncode(notifyName)}, '
        '${jsonEncode(triggerPayload)});',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 自检
  // ---------------------------------------------------------------------------
  Future<void> _runSelfTest() async {
    try {
      final String raw = await _host.runJsResult(
        'JSON.stringify(window.__CX_SHELL__ ? window.__CX_SHELL__.selfTest() '
        ': {missing:true})',
      );
      final String text = unwrapJsString(raw);
      _lastSelfTest = text;
      final Object? decoded = jsonDecode(text);
      if (!mounted) return;
      setState(() {
        _selfTest = decoded is Map<String, dynamic>
            ? Map<String, Object?>.from(decoded)
            : <String, Object?>{'raw': text};
      });
      _log.add(LogKind.info, 'selfTest',
          text.length > 260 ? '${text.substring(0, 260)}…' : text);
    } catch (e) {
      _log.add(LogKind.error, 'selfTest', '$e');
    }
  }

  // ---------------------------------------------------------------------------
  // 宿主回调
  // ---------------------------------------------------------------------------
  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  void _openUrlFromPage(String url) {
    _log.add(LogKind.info, 'openUrl', url);
    if (url.startsWith('http')) {
      _loadUrl(url);
    } else {
      _toast('宿主未处理：$url');
    }
  }

  /// 页面要开新窗口（`target=_blank` / `window.open`）：**压一个新的控制台页**。
  ///
  /// 为什么不原地跳转：学习通一个课程/章节页点下去十几层，混进同一条历史里
  /// 后退就找不回原页面；新页面各自独立 WebView + 独立历史，感官上仍在 App 内
  /// （而不是 WebView2 自带的浏览器弹窗，那个连我们的桥和注入脚本都没有）。
  ///
  /// 注入脚本侧见 `cx_bridge.js` 的 `newWindowAsPage`；op 名 `host.openWindow`。
  void _openInNewPage(String url, String title) {
    final String target = url.trim();
    if (target.isEmpty) return;
    final String name = title.trim().isEmpty ? '新窗口' : title.trim();
    _log.add(LogKind.info, 'openWindow', '$name → $target');
    final Future<void>? pushed = AppNavigator.push<void>(
      WebConsolePage(
        title: name,
        initialUrl: target,
        uaPolicy: widget.uaPolicy,
        userAgentOverride: widget.userAgentOverride,
      ),
    );
    if (pushed == null) {
      // 导航器还没起来（极早期）→ 退化成原地跳转，别把链接丢了
      _loadUrl(target);
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------
  String get _displayTitle {
    if (_pageTitle.isNotEmpty) return _pageTitle;
    final String host = Uri.tryParse(_currentUrl)?.host ?? '';
    if (host.isNotEmpty) return host;
    return widget.title;
  }

  String get _hostLabel {
    final Uri? uri = Uri.tryParse(_currentUrl);
    if (uri == null || uri.host.isEmpty) return '点标题输入地址';
    final String path = uri.path.isEmpty ? '/' : uri.path;
    return '${uri.host}$path';
  }

  /// 左返回：**先退网页**，网页没有可退的历史时才退出当前页面。
  Widget _buildLeading(BuildContext context) {
    return IconButton(
      tooltip: '返回',
      icon: const Icon(Icons.arrow_back, size: 20),
      onPressed: _goBackOrClose,
    );
  }

  Future<void> _goBackOrClose() async {
    bool can = false;
    try {
      can = await _host.canGoBack();
    } catch (_) {
      // 宿主不可用（测试桩）→ 按"退出页面"处理
    }
    if (!mounted) return;
    if (can) {
      await _host.goBack();
      return;
    }
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  /// 点标题：弹地址对话框（默认填当前网址）；地址没变就什么都不做。
  Future<void> _promptUrl() async {
    final String initial = _currentUrl.isNotEmpty ? _currentUrl : _config.url;
    final String? raw = await showConsoleUrlDialog(context, initial: initial);
    if (!mounted || raw == null) return;
    final String target = normalizeBrowserUrl(raw);
    if (target.isEmpty || target == _currentUrl) return;
    await _loadUrl(target);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.embedded ? null : _buildLeading(context),
        titleSpacing: widget.embedded ? 12 : 0,
        title: InkWell(
          // 点标题 = 改地址
          onTap: _promptUrl,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  _displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  _hostLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ),
        actions: _buildActionWidgets(context),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(_segments.isEmpty ? 3 : 52),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (_segments.isNotEmpty)
                ConsoleSegmentBar(
                  segments: _segments,
                  index: _segmentIndex,
                  onSelected: _selectSegment,
                ),
              SizedBox(
                height: 3,
                child: _progress > 0 && _progress < 1
                    ? LinearProgressIndicator(value: _progress, minHeight: 3)
                    : const SizedBox(height: 3),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: <Widget>[
          if (_adviceCtl.advice != null)
            ConsoleAdviceBanner(
              advice: _adviceCtl.advice!,
              onDismiss: () => _adviceCtl.dismiss(_adviceCtl.advice!),
            ),
          if (_error != null)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.errorContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                'WebView: $_error',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                  fontSize: 12,
                ),
              ),
            ),
          // 滚轮/触摸交给 WebView 自己处理（flutter_inappwebview 的 platform view 会转发）。
          Expanded(child: _host.buildView(context)),
        ],
      ),
    );
  }

  /// 顶栏按钮：刷新 / 信息常驻；「更多」里是收藏夹、历史记录、位置库、桥设置、退出。
  ///
  /// **更多菜单常驻**；「退出」= 直接退出本页，不退网页；收藏与历史为两个独立入口。
  List<Widget> _buildActionWidgets(BuildContext context) {
    return <Widget>[
      ...widget.extraActions,
      IconButton(
        tooltip: '刷新',
        icon: const Icon(Icons.refresh, size: 22),
        onPressed: _reloadPage,
      ),
      IconButton(
        tooltip: '状态 / 自检 / 日志',
        icon: const Icon(Icons.info_outline, size: 22),
        onPressed: _openInfo,
      ),
      PopupMenuButton<String>(
        tooltip: '更多',
        icon: const Icon(Icons.more_vert),
        onSelected: (String id) {
          switch (id) {
            case 'favorites':
              _openFavorites();
              break;
            case 'history':
              _openHistory();
              break;
            case 'locations':
              showSignLocationLibrary(
                context,
                readPageLocation: _readPageLocation,
              );
              break;
            case 'settings':
              _openSettings();
              break;
            case 'exit':
              // 直接退出本页：不调用 goBack，页面不会再退一层
              Navigator.of(context).pop();
              break;
          }
        },
        itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
          if (widget.showBookmarks)
            const PopupMenuItem<String>(
              value: 'favorites',
              child: ConsoleMenuRow(Icons.star_outline, '收藏夹'),
            ),
          if (widget.showBookmarks)
            const PopupMenuItem<String>(
              value: 'history',
              child: ConsoleMenuRow(Icons.history, '历史记录'),
            ),
          const PopupMenuItem<String>(
            value: 'locations',
            child: ConsoleMenuRow(Icons.place_outlined, '位置库'),
          ),
          const PopupMenuItem<String>(
            value: 'settings',
            child: ConsoleMenuRow(Icons.tune, '桥设置'),
          ),
          const PopupMenuDivider(),
          const PopupMenuItem<String>(
            value: 'exit',
            child: ConsoleMenuRow(Icons.exit_to_app, '退出'),
          ),
        ],
      ),
    ];
  }

  /// 顶栏/信息面板里显示的一句话：本页 UA 属于哪一端。
  String get _uaTag {
    final String surface = UaPresets.policyLabel(_effectivePolicy);
    return 'UA $surface';
  }

  // ---------------------------------------------------------------------------
  // 信息面板（原状态条 + 探针 + 自检 + 日志入口）
  // ---------------------------------------------------------------------------
  void _openInfo() {
    showConsoleInfoSheet(
      context,
      log: _log,
      currentUrl: _currentUrl,
      uaTag: _uaTag,
      policyLabel: UaPresets.policyLabel(_effectivePolicy),
      hasSelfTest: _selfTest.isNotEmpty,
      onSelfTest: _runSelfTest,
      onOpenLog: _openLog,
      onCookieLogin: _cookieLoginFromInfo,
      onCaptureSession: _captureSessionFromPage,
    );
  }

  /// 信息面板里的「Cookie 登录」：注入后换 SSO 凭据并重载。
  Future<void> _cookieLoginFromInfo() async {
    final int? n = await showCookieLoginDialog(context);
    if (n == null || n == 0) return;
    final SsoBootstrapResult sso = await refreshSsoCredential();
    _log.add(LogKind.info, 'cookie',
        '注入 $n 个字段 → ${Account.instance.describe()}；${sso.message}');
    if (!mounted) return;
    await _reloadPage();
  }

  /// 信息面板里的「读取登录态」：从当前宿主读 cookie 存进 App。
  Future<void> _captureSessionFromPage() async {
    final String c = await Account.instance.captureFromWebView();
    if (!mounted) return;
    if (c.isEmpty) {
      _toast('没读到 cookie：先在页面里登录成功再试');
      return;
    }
    final SsoBootstrapResult sso = await refreshSsoCredential();
    _toast('已保存登录态：${Account.instance.describe()}；${sso.message}');
  }

  // ---------------------------------------------------------------------------
  // 收藏夹
  // ---------------------------------------------------------------------------
  Future<void> _openFavorites() {
    return showConsoleFavoritesSheet(
      context,
      currentUrl: _currentUrl,
      currentTitle: _displayTitle,
      onOpenFavorite: _openFavorite,
      onToast: _toast,
    );
  }

  Future<void> _openHistory() {
    return showConsoleHistorySheet(
      context,
      onLoadUrl: _loadUrl,
      onToast: _toast,
    );
  }

  /// 打开收藏项：地址 + UA 策略一起切（收藏项自带端别）。
  ///
  /// 内置测试页（`cx://bridge-test`）也走 `_loadUrl`，那里统一处理伪地址 → `loadHtml`。
  Future<void> _openFavorite(WebFavorite f) async {
    if (f.url.isEmpty) return;
    if (f.policy != _effectivePolicy) {
      setState(() {
        _policyOverride = f.policy;
        _ua = _resolvePolicyUa();
      });
      await _host.setUserAgent(_ua);
      _log.add(LogKind.info, 'ua', '收藏「${f.title}」→ ${UaPresets.policyLabel(f.policy)}');
    }
    await _loadUrl(f.url);
  }

  // ---------------------------------------------------------------------------
  // 桥设置（单次验证参数）
  // ---------------------------------------------------------------------------
  Future<void> _openSettings() async {
    final ConsoleBridgeSettings? result = await showConsoleBridgeSettingsDialog(
      context,
      config: _config,
      currentUa: _ua,
    );
    if (result == null) return;
    if (result.ua.isNotEmpty && result.ua != _ua) {
      _ua = result.ua;
    }
    _config.userAgent = _ua;
    _config.cookie = result.cookie;
    final String shim = await BridgeAssets.load();
    await _applyConfigToHost(shim);
    await _reloadPage();
    if (!mounted) return;
    setState(() {});
  }

  void _openLog() {
    showConsoleLogSheet(
      context,
      log: _log,
      hasSelfTest: _selfTest.isNotEmpty,
      selfTestText: _lastSelfTest,
      onSelfTest: _runSelfTest,
    );
  }
}
