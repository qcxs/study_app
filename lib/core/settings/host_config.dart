import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/platform/local_env.dart';
import 'package:study_app/core/ua/ua_presets.dart';

/// 单页宿主配置。所有与“网页验证”相关的开关都在这里。
class HostConfig {
  HostConfig({
    required this.url,
    required this.userAgent,
    this.cookie = '',
    this.fakeDeviceEnv = true,
    this.suppressVisibilityEvents = true,
    this.allowCopyPaste = true,
    this.newWindowAsPage = true,
    this.maskAutomation = true,
    this.fakeScreenMetrics = true,
    this.strictUnknownBridge = false,
    this.assumeLoggedIn = true,
    this.cxcid = '',
    this.cxSecret = '',
    this.signDeviceCode = '',
    this.signUserName = '',
    this.signFid = '',
    this.autoInjectOnStart = true,
    this.screenWidth = 1080,
    this.screenHeight = 2400,
    this.screenDpr = 2.75,
    this.appVersionName = '7.0.6',
    this.appVersionCode = 10997,
    this.packageName = 'com.chaoxing.mobile',
  });

  /// 打开的目标页（考试页/课程页/登录页都行）。
  String url;

  /// 自定义 UA。学习通 H5 会用 UA 判断“是否在官方客户端内”，
  /// 默认值按 Android 13 + WebView 126 拼装，末尾标记可在调试时校准。
  String userAgent;

  /// 附加 Cookie，格式 `name=value; name2=value2`，为空则不注入。
  String cookie;

  /// 桥的 env.* 应答是否返回伪造的真机信息。
  bool fakeDeviceEnv;

  /// 吞掉 visibilitychange / blur / pagehide，绕过“切屏”检测。
  bool suppressVisibilityEvents;

  /// 解除 oncopy / onpaste / oncontextmenu 等禁用。
  bool allowCopyPaste;

  /// 把 `target=_blank` / `window.open` 变成「宿主里新开一个页面」。
  ///
  /// 关掉的话就是平台默认行为：Windows 上 WebView2 会弹它自带的浏览器窗口
  /// （带地址栏、前进后退），既跳出 App，也没有桥与注入脚本。
  bool newWindowAsPage;

  /// 遮蔽 navigator.webdriver、devtools 尺寸差等自动化特征。
  bool maskAutomation;

  /// 伪造 screen.* 与 devicePixelRatio。
  bool fakeScreenMetrics;

  /// 未知桥方法是否让 JS 侧 Promise 直接 reject（默认 false：返回 null 并记录）。
  bool strictUnknownBridge;

  /// 全局默认值（设置页可切）。登录确认页依赖它：推 {status:1} 页面才会 POST /authlogin。
  /// 真正的值存在 [AppSettings] 里（持久化），这里只是转发，避免老代码到处改。
  static bool get assumeLoggedInDefault => AppSettings.instance.assumeLoggedIn;

  static set assumeLoggedInDefault(bool value) {
    // 老调用点（设置页开关）仍然可用；忽略返回值即可。
    AppSettings.instance.setAssumeLoggedIn(value);
  }

  /// 页面问「客户端登录状态」时回答什么。
  /// 登录确认页（toauthlogin）会 `jsBridge.bind('CLIENT_LOGIN_STATUS')` 等 native 推送
  /// `{status:1}` 才去 POST /authlogin —— 本字段就是那个推送的内容。
  bool assumeLoggedIn;

  /// 表单签名用的客户端 id（`cxcid`）。官方在登录后由服务端下发、存进 Account。
  /// 未知时留空：页面仍能拿到签名，但 `_cxcid` 为空。
  String cxcid;

  /// `signToken` 的盐（官方 `ae4.c()` 的 secret，同样来自登录态）。
  /// 留空时 signToken = md5(拼接串)，与官方在“无盐”情况下的等价。
  String cxSecret;

  /// 签到设备码（页面 `CLIENT_DEVICE_FLAG` 的应答内容）。
  /// 按账号保存（`AccountEntry.signDeviceCode`），换号即换码。
  String signDeviceCode;

  /// 签到页 `CLIENT_GET_USERINFO` 的应答：姓名 / 单位 id。
  /// 页面用它填 `name` 与 `#fid`（不填会变成空串 / 0）。
  String signUserName;
  String signFid;

  /// URL 加载开始时是否自动注入桥脚本。
  bool autoInjectOnStart;

  int screenWidth;
  int screenHeight;
  double screenDpr;

  String appVersionName;
  int appVersionCode;
  String packageName;

  static const String defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 13; 23049RAD8C Build/TKQ1.220905.001; wv) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
      'Chrome/126.0.6478.186 Mobile Safari/537.36 chaoxing/7.0.6';

  /// 登录页（passport2）用的浏览器 UA。
  /// 登录页只认 PC UA；用 App UA 打开会被重定向到下载页。
  /// 注意：只在「登录」这一个页面覆盖，其它页面按设置走（`UaPolicy`）。
  static const String pcUserAgent = UaPresets.pcBrowserUa;

  /// 默认配置：优先用本地环境模板（local_env.dart），
  /// 没有时用**设置页里选定的 UA**。
  static HostConfig defaults() {
    final AppSettings settings = AppSettings.instance;
    final bool localReady = LocalEnv.enabled;
    return HostConfig(
      url: localReady ? LocalEnv.examUrl : 'https://i.chaoxing.com',
      userAgent: localReady ? LocalEnv.userAgent : settings.resolveUserAgent(),
      cookie: localReady ? LocalEnv.cookie : '',
      assumeLoggedIn: settings.assumeLoggedIn,
      // 考试端表单签名用的凭据：登录后由 SSO 换取（core/sso_client.dart），
      // 没有时保持空串（服务端会判非法）。
      cxcid: settings.ssoCid,
      cxSecret: settings.ssoSecret,
      signDeviceCode: Account.instance.signDeviceCode,
      signUserName: Account.instance.activeName,
      signFid: (Account.instance.activeEntry?.fid.isNotEmpty ?? false)
          ? Account.instance.activeEntry!.fid
          : (Account.cookieValue(Account.instance.cookie, 'fid') ?? ''),
    );
  }

  /// 注入到页面里的 `window.__CX_SHELL_CONFIG__`。
  Map<String, Object?> toJsConfig() => <String, Object?>{
        'suppressVisibilityEvents': suppressVisibilityEvents,
        'allowCopyPaste': allowCopyPaste,
        'newWindowAsPage': newWindowAsPage,
        'maskAutomation': maskAutomation,
        'fakeScreenMetrics': fakeScreenMetrics,
        'fakeDeviceEnv': fakeDeviceEnv,
        'assumeLoggedIn': assumeLoggedIn,
        'cxcid': cxcid,
        'cxSecret': cxSecret,
        'deviceCode': signDeviceCode,
        'signUserName': signUserName,
        'signFid': signFid,
        'screen': <String, Object?>{
          'width': screenWidth,
          'height': screenHeight,
          'dpr': screenDpr,
        },
      };

  /// env.device 的应答载荷（伪造的真机指纹）。
  Map<String, Object?> devicePayload() => <String, Object?>{
        'brand': 'Xiaomi',
        'manufacturer': 'Xiaomi',
        'model': '23049RAD8C',
        'device': 'marble',
        'product': 'marble',
        'hardware': 'qcom',
        'board': 'marble',
        'sdkInt': 33,
        'release': '13',
        'abi': 'arm64-v8a',
        'isEmulator': false,
        'isRooted': false,
        'isDebuggerConnected': false,
        'screenWidth': screenWidth,
        'screenHeight': screenHeight,
        'density': screenDpr,
      };

  /// env.app 的应答载荷。
  Map<String, Object?> appPayload() => <String, Object?>{
        'packageName': packageName,
        'versionName': appVersionName,
        'versionCode': appVersionCode,
        'channel': 'android',
        'userAgent': userAgent,
      };
}