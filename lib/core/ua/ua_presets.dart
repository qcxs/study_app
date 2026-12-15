import 'package:flutter/foundation.dart';

import 'package:study_app/core/ua/ua_algorithm.dart';
import 'package:study_app/core/ua/ua_types.dart';

export 'package:study_app/core/ua/ua_types.dart';

/// 内置 UA 库 + 自动选择规则。
///
/// 设计取舍（重要）：**「按设备类型自动选」不等于「考试页该用哪个 UA」**。
/// 手机端考试门只认 App UA，PC 门只认 `chaoxingExamPc_electron`，两条门互不认账。所以：
///   * 设置里的模式决定**全局默认 UA**（网页/课程/消息等跟随）；
///   * 考试页与扫码确认页用 [UaPolicy.mobile] 钉死手机档，登录页用
///     [UaPolicy.pcBrowser] 钉死桌面浏览器 —— 页面级约束优先于全局设置。
class UaPresets {
  UaPresets._();

  static const String mobileDefaultId = 'mobile-706-343';
  static const String pcDefaultId = 'pc-electron-706';

  /// PC 档：按官方 PC 客户端算法现算的形态（版本自动跟随线上最新版）。
  static const String pcClientId = 'pc-client-1000371';

  /// 登录页 / PC 端「纯浏览器」UA（桌面 Chrome；登录页只认 PC UA）。
  static const String pcBrowserUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36';

  /// 电脑客户端 UA —— `chaoxingExamPc_electron` 是 PC 考试门的唯一判据
  /// （页面侧 `isChaoXingExamPcElectron()` 与本串同一个约定）。
  static const String pcElectronUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36 '
      'chaoxingExamPc_electron/7.0.6';

  /// 手机档（按算法生成）。
  ///
  /// agentCode 是各构建里的硬编码常量（7.0.6 反编译：`fdh.a()=0x157=343`；
  /// 7.0.2 时代是 264），不是版本号推出来的。这里按已知构建列几档，
  /// 设置里还能手填覆盖（见 `AppSettings.agentCodeOverride`）。
  static const List<UaPreset> mobilePresets = <UaPreset>[
    UaPreset(
      id: mobileDefaultId,
      label: '手机 App 7.0.6（agentCode 343）',
      detail: 'Xiaomi 23049RAD8C · Android 13 · 与 7.0.6 构建常量一致（343），考试/版本门认这一档',
      kind: UaKind.mobile,
      httpAgent:
          'Mozilla/5.0 (Linux; Android 13; 23049RAD8C Build/TKQ1.220905.001; wv) '
          'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
          'Chrome/126.0.6478.186 Mobile Safari/537.36',
      model: '23049RAD8C',
      versionName: '7.0.6',
      versionCode: 10997,
      agentCode: '343',
    ),
    UaPreset(
      id: 'mobile-707-343',
      label: '手机 App 7.0.7（agentCode 343）',
      detail: '应用商店版 7.0.7（10998）· 与 7.0.6 同为 343，真机抓包形态',
      kind: UaKind.mobile,
      httpAgent:
          'Mozilla/5.0 (Linux; Android 13; 23049RAD8C Build/TKQ1.221114.001; wv) '
          'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
          'Chrome/126.0.6478.186 Mobile Safari/537.36',
      model: '23049RAD8C',
      versionName: '7.0.7',
      versionCode: 10998,
      agentCode: '343',
    ),
    UaPreset(
      id: 'mobile-706-264',
      label: '手机 App 7.0.6（agentCode 264，旧值）',
      detail: '7.0.2 时代的常量；agentCode < 340 走普通表单，但考试门可能判「低版本」',
      kind: UaKind.mobile,
      httpAgent:
          'Mozilla/5.0 (Linux; Android 13; 23049RAD8C Build/TKQ1.220905.001; wv) '
          'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
          'Chrome/126.0.6478.186 Mobile Safari/537.36',
      model: '23049RAD8C',
      versionName: '7.0.6',
      versionCode: 10997,
      agentCode: '264',
    ),
    UaPreset(
      id: 'mobile-672-311',
      label: '手机 App 6.7.2（agentCode 311）',
      detail: 'SM-N9006 · Android 15',
      kind: UaKind.mobile,
      httpAgent:
          'Mozilla/5.0 (Linux; Android 15; SM-N9006 Build/V417IR; wv) '
          'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
          'Chrome/110.0.5481.154 Mobile Safari/537.36',
      model: 'SM-N9006',
      versionName: '6.7.2',
      versionCode: 10936,
      agentCode: '311',
    ),
    UaPreset(
      id: 'mobile-pixel-264',
      label: 'Pixel 6 · Android 14（agentCode 264）',
      detail: '另一种机型指纹，可用于手机端考试门',
      kind: UaKind.mobile,
      httpAgent:
          'Mozilla/5.0 (Linux; Android 14; Pixel 6 Build/UQ1A.240205.004; wv) '
          'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
          'Chrome/120.0.6099.230 Mobile Safari/537.36',
      model: 'Pixel 6',
      versionName: '7.0.6',
      versionCode: 10997,
      agentCode: '264',
    ),
  ];

  /// PC 档（固定字符串 / 官方算法）。
  static const List<UaPreset> pcPresets = <UaPreset>[
    UaPreset(
      id: pcDefaultId,
      label: '电脑客户端（Electron 7.0.6）',
      detail: '带 chaoxingExamPc_electron 标记 → 过 PC 考试门；交卷需 window.jsBridge（本宿主已内置）',
      kind: UaKind.pc,
      fixed: pcElectronUa,
    ),
    UaPreset(
      id: pcClientId,
      label: '电脑客户端（官方 UA · 版本自动跟随）',
      detail: '按 PC 客户端真实算法现算 schild，版本号打线上最新版；服务端会当成"最新电脑客户端"',
      kind: UaKind.pc,
      pcClient: true,
    ),
    UaPreset(
      id: 'pc-browser',
      label: '桌面浏览器（Chrome 158）',
      detail: '登录页只认它；用 App UA 开登录页会被重定向到下载页',
      kind: UaKind.pc,
      fixed: pcBrowserUa,
    ),
  ];

  static List<UaPreset> get all => <UaPreset>[...mobilePresets, ...pcPresets];

  static List<UaPreset> ofKind(UaKind kind) =>
      kind == UaKind.mobile ? mobilePresets : pcPresets;

  /// 按 id 找预设；找不到返回 null（避免 `firstWhere` 抛异常）。
  static UaPreset? byIdOrNull(String id) {
    for (final UaPreset p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 按 id 找预设；找不到回落到该档默认值。
  static UaPreset byId(String id, {UaKind? fallbackKind}) {
    final UaPreset? p = byIdOrNull(id);
    if (p != null) return p;
    final UaKind kind = fallbackKind ??
        (deviceIsDesktop ? UaKind.pc : UaKind.mobile);
    return byId(defaultIdFor(kind));
  }

  static String defaultIdFor(UaKind kind) =>
      kind == UaKind.mobile ? mobileDefaultId : pcDefaultId;

  /// 当前设备是不是「桌面」（决定 auto 模式走哪一档）。
  ///
  /// 用平台而不是屏幕宽度判断：桌面窗口被拉窄时仍然是桌面设备，
  /// 手感上不该突然换成手机 UA。
  static bool get deviceIsDesktop {
    if (kIsWeb) return true;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        return false;
      case TargetPlatform.windows:
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
      case TargetPlatform.fuchsia:
        return true;
    }
  }

  /// auto 模式已取消：改为**首次启动按平台定一次**（见 [defaultMode]）。
  /// 这里保留「按平台推断」的能力，供首次启动与迁移旧值使用。
  static UaKind get autoKind => deviceIsDesktop ? UaKind.pc : UaKind.mobile;

  /// 首次启动（或旧值 `auto`/`custom` 迁移时）该选哪一档：桌面 → PC，手机 → 手机端。
  static UaMode get defaultMode =>
      deviceIsDesktop ? UaMode.pc : UaMode.mobile;

  /// 解析出最终 UA。
  ///
  /// [pcVersion] / [apkVersion] 是**线上最新版本**（`VersionWatch` 探测得到）；
  /// 传了就覆盖预设里的版本号，让上报的版本跟上官方。
  static String resolve({
    required UaMode mode,
    required String presetId,
    required String uniqueId,
    String? pcVersion,
    String? apkVersion,
    String agentCodeOverride = '',
  }) {
    // 档位决定一切：预设、版本号来源、agentCode 覆盖都按档走。
    return _buildVersioned(
      _pickForKind(presetId, mode.kind),
      uniqueId,
      pcVersion,
      apkVersion,
      mode == UaMode.mobile ? agentCodeOverride : '',
    );
  }

  /// 按档位把对应版本号塞进预设（PC 用 pcVersion，手机用 apkVersion）。
  ///
  /// [agentCodeOverride] 只对手机档生效（PC UA 里没有这一段）。
  static String _buildVersioned(
    UaPreset preset,
    String uniqueId,
    String? pcVersion,
    String? apkVersion, [
    String agentCodeOverride = '',
  ]) {
    final String? version =
        preset.kind == UaKind.pc ? pcVersion : apkVersion;
    return preset.build(
      uniqueId,
      version: version,
      agentCode: preset.kind == UaKind.mobile ? agentCodeOverride : null,
    );
  }

  /// 页面级策略解析：`follow` 交给全局设置（打开页面时一次性取当前档）。
  static String resolveForPolicy({
    required UaPolicy policy,
    required UaMode mode,
    required String presetId,
    required String uniqueId,
    required String followUa,
    String? pcVersion,
    String? apkVersion,
    String agentCodeOverride = '',
  }) {
    switch (policy) {
      case UaPolicy.follow:
        return followUa;
      case UaPolicy.mobile:
        return _buildVersioned(_pickForKind(presetId, UaKind.mobile), uniqueId, pcVersion,
            apkVersion, agentCodeOverride);
      case UaPolicy.pcBrowser:
        return pcBrowserUa;
      case UaPolicy.pcExam:
        return _buildVersioned(
            _pickForKind(presetId, UaKind.pc), uniqueId, pcVersion, apkVersion);
    }
  }

  /// 策略的中文说明（控制台状态条 / 桥设置里显示）。
  static String policyLabel(UaPolicy policy) {
    switch (policy) {
      case UaPolicy.follow:
        return '跟随设置';
      case UaPolicy.mobile:
        return '手机档';
      case UaPolicy.pcBrowser:
        return '桌面浏览器';
      case UaPolicy.pcExam:
        return '电脑客户端';
    }
  }

  /// 取某档的预设：给的 id 属于该档就用它，否则用该档默认值。
  static UaPreset _pickForKind(String presetId, UaKind kind) {
    final UaPreset? p = byIdOrNull(presetId);
    if (p != null && p.kind == kind) return p;
    return byId(defaultIdFor(kind));
  }

  /// 当前设置会解析成什么（给设置页/状态条用的一句话）。
  static String describeMode({
    required UaMode mode,
    required String presetId,
  }) {
    final UaPreset p = _pickForKind(presetId, mode.kind);
    return '${mode.label} · ${p.label}';
  }

  /// 模式的中文名（下拉/分段控件用）。
  static String modeLabel(UaMode mode) => mode.label;

  /// 该 UA 会不会要求 native 签名（agentCode >= 340），设置页直接显示。
  static bool requiresSignature(String ua) =>
      UaAlgorithm.signatureRequired(ua);

  /// 生成一个 32 hex 的设备 id（`uniqueId`）。
  static String generateUniqueId(int Function(int max) nextInt) {
    const String hex = '0123456789abcdef';
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < 32; i++) {
      sb.write(hex[nextInt(16)]);
    }
    return sb.toString();
  }
}