import 'dart:math';

import 'package:flutter/material.dart';

import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/ua/pc_ua_algorithm.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/core/api/version_watch.dart';

/// 全 App 的可持久化设置（`ChangeNotifier`，走 [AppStore] 落盘）。
///
/// 为什么不用 Provider：本项目没有状态管理依赖，设置项又只有几个，
/// 一个全局单例 + `AnimatedBuilder`/`ListenableBuilder` 足够，
/// 少一层依赖也少一层「App 起不来」的可能。
///
/// 键名统一 `ua.*` / `bridge.*` 前缀，方便以后按模块清理。
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  // 存储键
  static const String keyUaMode = 'ua.mode';
  static const String keyUaPreset = 'ua.preset';
  static const String keyUniqueId = 'ua.uniqueId';

  /// uniqueId 的合法形态：32 位小写 hex（UA 的 schild / 后缀、SSO 的 device_id 都用它）。
  static final RegExp uniqueIdPattern = RegExp(r'^[0-9a-f]{32}$');

  static bool isValidUniqueId(String value) =>
      uniqueIdPattern.hasMatch(value.trim().toLowerCase());
  static const String keyAgentCode = 'ua.agentCode';
  static const String keyAssumeLoggedIn = 'bridge.assumeLoggedIn';
  static const String keyThemeMode = 'ui.themeMode';
  static const String keyFavorites = 'web.favorites';
  static const String keyVersions = 'ua.versions';
  static const String keyAutoVersion = 'ua.autoVersion';
  static const String keyInjectScripts = 'inject.enabled';
  static const String keySsoCid = 'sso.cid';
  static const String keySsoSecret = 'sso.secret';
  static const String keySsoAt = 'sso.at';
  /// 拍照签到用的本地照片路径（桌面端）。空 = 未配置。
  static const String keySignPhotoPath = 'sign.photoPath';

  /// 旧版自定义 UA 键名（只用于清理旧库数据，不参与解析）。
  static const String legacyKeyUaCustom = 'ua.custom';

  /// 「用户脚本全关」的落盘标记（空串会与「从没设置过」混淆，所以用 `-`）。
  static const String injectNoneMarker = '-';

  UaMode _uaMode = UaMode.mobile;
  String _uaPresetId = '';
  String _uniqueId = '';
  String _agentCodeOverride = '';
  bool _assumeLoggedIn = true;
  ThemeMode _themeMode = ThemeMode.system;
  String _favoritesJson = '';
  bool _loaded = false;
  UaVersionInfo _versionInfo = UaVersionInfo.empty;
  bool _autoVersionCheck = true;
  bool _refreshingVersions = false;
  String _injectScripts = '';
  String _ssoCid = '';
  String _ssoSecret = '';
  int _ssoAt = 0;
  String _signPhotoPath = '';

  UaMode get uaMode => _uaMode;

  /// 当前档位对应的「端」——UA 与链接一起切（见 `core/cx_target.dart`）。
  CxSurface get uaSurface => _uaMode.surface;

  /// 当前选中的预设 id（空 = 用该档默认值）。
  String get uaPresetId => _uaPresetId;

  /// 本安装实例的设备 id（UA 里的 `uniqueId`，32 hex）。
  String get uniqueId => _uniqueId;

  /// 手机档 UA 的 agentCode 覆盖（空串 = 用预设里那一档的值）。
  ///
  /// agentCode 是各构建的硬编码常量（7.0.6=343、7.0.2=264…），不是版本号推导的；
  /// 考试/版本门会按它判断，所以允许手填（例如试 `999`）。
  String get agentCodeOverride => _agentCodeOverride;

  /// 页面问「客户端登录了吗」时回答什么（登录确认页依赖它）。
  bool get assumeLoggedIn => _assumeLoggedIn;

  /// 主题模式（跟随系统 / 浅色 / 深色），持久化。
  ThemeMode get themeMode => _themeMode;

  /// 用户收藏（JSON 串，解析在 `WebFavorites`，避免 core 依赖 features）。
  String get favoritesJson => _favoritesJson;

  bool get loaded => _loaded;

  /// 最近一次版本探测结果（线上最新 PC / APK 版本）。
  UaVersionInfo get versionInfo => _versionInfo;

  /// 是否允许自动探测版本（默认开）。
  bool get autoVersionCheck => _autoVersionCheck;

  /// 是否正在探测（UI 用来转圈/禁用按钮）。
  bool get refreshingVersions => _refreshingVersions;

  /// 用户脚本的原始落盘值（逗号分隔 id）。
  ///
  /// 空串 = **从没设置过**（此时由 `UserScripts.defaults()` 决定开哪些）；
  /// `-` = 用户把所有脚本都关了。解析放 [UserScripts]，避免 core 依赖 inject。
  String get injectScriptsRaw => _injectScripts;

  /// SSO 换来的表单签名凭据（`cxcid` / `cxSecret`），见 `core/sso_client.dart`。
  ///
  /// 与登录会话绑定：换号 / 重新登录后要重新取（`ssoAt` 是取得时间）。
  String get ssoCid => _ssoCid;

  String get ssoSecret => _ssoSecret;

  int get ssoAt => _ssoAt;

  /// 拍照签到用的本地照片路径；空表示未配置。
  String get signPhotoPath => _signPhotoPath;

  bool get hasSsoCredential => _ssoCid.isNotEmpty && _ssoSecret.isNotEmpty;

  /// 生成 UA 时用的 PC 版本：优先线上最新版，没有探测结果则用兜底值。
  String get pcVersionForUa =>
      _versionInfo.pcVersion ?? VersionWatch.fallbackPcVersion;

  /// 生成 UA 时用的 APK 版本：同上。
  ///
  /// 注意：**只替换 versionName，不动 versionCode**（versionCode 用来过"版本下限"）。
  String get apkVersionForUa =>
      _versionInfo.apkVersion ?? VersionWatch.fallbackApkVersion;

  /// 冷启动调用：读盘 → 补齐缺省值（首次运行生成 uniqueId）。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final AppStore store = AppStore.instance;
    await store.init();
    // 上一版把设置写在 settings.json 里；首次启动导入一次（sembast 单库）
    await store.migrateLegacyJson();

    _uaMode = _parseMode(store.getString(keyUaMode, ''));
    // 「自动 / 自定义」已取消：首次启动或读到旧值时按平台定一次并落盘，
    // 这样第一次跑在什么平台上，之后就一直保持那个档（用户可显式改）。
    if (store.getString(keyUaMode, '') != _uaMode.name) {
      await store.set(keyUaMode, _uaMode.name);
    }
    _uaPresetId = store.getString(keyUaPreset, '');
    _agentCodeOverride = store.getString(keyAgentCode, '');
    _assumeLoggedIn = store.getBool(keyAssumeLoggedIn, true);
    _themeMode = _parseThemeMode(store.getString(keyThemeMode, ThemeMode.system.name));
    _favoritesJson = store.getString(keyFavorites, '');
    _versionInfo = UaVersionInfo.decode(store.getString(keyVersions, ''));
    _autoVersionCheck = store.getBool(keyAutoVersion, true);
    _injectScripts = store.getString(keyInjectScripts, '');
    _ssoCid = store.getString(keySsoCid, '');
    _ssoSecret = store.getString(keySsoSecret, '');
    _ssoAt = store.getInt(keySsoAt, 0);
    _signPhotoPath = store.getString(keySignPhotoPath, '');

    String id = store.getString(keyUniqueId, '').trim().toLowerCase();
    if (!isValidUniqueId(id)) {
      id = UaPresets.generateUniqueId(_secureRandom.nextInt);
      await store.set(keyUniqueId, id);
    }
    _uniqueId = id;

    notifyListeners();
  }

  static final Random _secureRandom = Random.secure();

  static UaMode _parseMode(String name) {
    for (final UaMode m in UaMode.values) {
      if (m.name == name) return m;
    }
    // 空串（首次启动）、旧的 `auto` / `custom` 都落到「按平台定一次」
    return UaPresets.defaultMode;
  }

  static ThemeMode _parseThemeMode(String name) {
    for (final ThemeMode m in ThemeMode.values) {
      if (m.name == name) return m;
    }
    return ThemeMode.system;
  }

  /// 当前设置解析出的 UA（全局默认；页面级 [UaPolicy] 见 `WebConsolePage`）。
  String resolveUserAgent() => UaPresets.resolve(
        mode: _uaMode,
        presetId: _uaPresetId,
        uniqueId: _uniqueId,
        pcVersion: pcVersionForUa,
        apkVersion: apkVersionForUa,
        agentCodeOverride: _agentCodeOverride,
      );

  /// 「手机 App 档」UA（含 `(schild:)`），**与全局 UA 设置无关**。
  ///
  /// 原生接口（`gas/clazz` 等）只认这个形态：桌面 UA 会直接 403。
  /// 所以章节/视频这类「APK 原生 API」一律用它，别用 [resolveUserAgent]。
  String buildMobileAppUa() {
    // 手机档预设可换机型/版本（设置里选），但**永远是手机档**，不受当前档位影响。
    final UaPreset preset = UaPresets.ofKind(UaKind.mobile).firstWhere(
      (UaPreset p) => p.id == _uaPresetId,
      orElse: () => UaPresets.byId(UaPresets.mobileDefaultId),
    );
    return preset.build(
      _uniqueId,
      version: apkVersionForUa,
      agentCode: _agentCodeOverride,
    );
  }

  /// 请求 PC 更新接口时上报的 UA（服务端据此判断"我方版本"）。
  ///
  /// 用当前已知的 PC 版本 + 本机 device id 现算一条合法 PC 客户端 UA；
  /// 版本比线上旧也不影响返回值（服务端总会回最新版）。
  String buildPcRequestUa() => PcUaAlgorithm.buildFull(
        version: pcVersionForUa,
        devId: _uniqueId,
      );

  /// 探测线上最新版本（PC + APK），成功则落盘并通知 UI。
  ///
  /// [force] 为 false 时，若自动探测被关闭或结果还新鲜就直接返回。
  Future<UaVersionInfo> refreshVersions({
    HttpTextGet? httpGet,
    bool force = false,
  }) async {
    if (!force) {
      if (!_autoVersionCheck) return _versionInfo;
      if (!VersionWatch.isStale(_versionInfo)) return _versionInfo;
    }
    if (_refreshingVersions) return _versionInfo;
    _refreshingVersions = true;
    notifyListeners();
    try {
      final UaVersionInfo info = await VersionWatch.check(
        httpGet: httpGet,
        pcUa: buildPcRequestUa(),
        machineId: _uniqueId,
      );
      // 全失败时保留上一次成功结果，只记错误（避免把好用版本清空）
      if (info.hasAny) {
        _versionInfo = info;
        await AppStore.instance.set(keyVersions, info.encode());
      } else {
        _versionInfo = UaVersionInfo(
          pcVersion: _versionInfo.pcVersion,
          apkVersion: _versionInfo.apkVersion,
          pcDownloadUrl: _versionInfo.pcDownloadUrl,
          apkDownloadUrl: _versionInfo.apkDownloadUrl,
          checkedAt: _versionInfo.checkedAt,
          error: info.error,
        );
      }
      return _versionInfo;
    } finally {
      _refreshingVersions = false;
      notifyListeners();
    }
  }

  Future<void> setAutoVersionCheck(bool value) async {
    if (_autoVersionCheck == value) return;
    _autoVersionCheck = value;
    notifyListeners();
    await AppStore.instance.set(keyAutoVersion, value);
  }

  /// 一句话描述当前解析结果（设置页 / 状态条用）。
  String describe() => UaPresets.describeMode(mode: _uaMode, presetId: _uaPresetId);

  /// 首次启动会选哪一档（设置页提示用；实际值已落盘，见 [uaMode]）。
  UaMode get platformDefaultMode => UaPresets.defaultMode;

  // ---------------------------------------------------------------------------
  // 写入（都会立即落盘 + 通知监听者）
  // ---------------------------------------------------------------------------
  /// 切档位。**只影响之后打开的页面**（UA 与链接在打开时一次性定），
  /// 已经打开的 WebView 不会被热替换。
  Future<void> setUaMode(UaMode mode) async {
    if (_uaMode == mode) return;
    _uaMode = mode;
    notifyListeners();
    await AppStore.instance.set(keyUaMode, mode.name);
  }

  Future<void> setUaPreset(String id) async {
    if (_uaPresetId == id) return;
    _uaPresetId = id;
    notifyListeners();
    await AppStore.instance.set(keyUaPreset, id);
  }

  /// 设置/清空 agentCode 覆盖（空串 = 回到预设值）。
  Future<void> setAgentCodeOverride(String code) async {
    final String v = code.trim();
    if (_agentCodeOverride == v) return;
    _agentCodeOverride = v;
    notifyListeners();
    await AppStore.instance.set(keyAgentCode, v);
  }

  Future<void> setAssumeLoggedIn(bool value) async {
    if (_assumeLoggedIn == value) return;
    _assumeLoggedIn = value;
    notifyListeners();
    await AppStore.instance.set(keyAssumeLoggedIn, value);
  }

  /// 记录 SSO 换到的签名凭据（`cid`/`sc` 与当次登录会话绑定）。
  Future<void> setSsoCredential({
    required String cid,
    required String sc,
    required int atMs,
  }) async {
    _ssoCid = cid;
    _ssoSecret = sc;
    _ssoAt = atMs;
    notifyListeners();
    await AppStore.instance.setAll(<String, Object?>{
      keySsoCid: cid,
      keySsoSecret: sc,
      keySsoAt: atMs,
    });
  }

  /// 设置拍照签到用的本地照片路径（空串 = 清空）。
  Future<void> setSignPhotoPath(String path) async {
    final String v = path.trim();
    if (_signPhotoPath == v) return;
    _signPhotoPath = v;
    notifyListeners();
    await AppStore.instance.set(keySignPhotoPath, v.isEmpty ? null : v);
  }

  /// 清掉签名凭据（退出登录 / 换号时调用）。
  Future<void> clearSsoCredential() async {    if (!hasSsoCredential && _ssoAt == 0) return;
    _ssoCid = '';
    _ssoSecret = '';
    _ssoAt = 0;
    notifyListeners();
    await AppStore.instance.setAll(<String, Object?>{
      keySsoCid: null,
      keySsoSecret: null,
      keySsoAt: null,
    });
  }

  /// 换一个新的设备 id（重置 `uniqueId`，会话不受影响）。
  Future<void> regenerateUniqueId() async {
    await setUniqueId(UaPresets.generateUniqueId(_secureRandom.nextInt));
  }

  /// 手动设置设备 id（32 位 hex）。返回是否写入成功。
  ///
  /// 注意：这是服务端判定“新设备”的依据；改它可能触发短信验证/风控，
  /// UI 必须配红字警告（见 `ua_group.dart`）。
  Future<bool> setUniqueId(String value) async {
    final String v = value.trim().toLowerCase();
    if (!isValidUniqueId(v)) return false;
    if (_uniqueId == v) return true;
    _uniqueId = v;
    notifyListeners();
    await AppStore.instance.set(keyUniqueId, v);
    return true;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await AppStore.instance.set(keyThemeMode, mode.name);
  }

  /// 保存收藏列表（JSON 串；结构与校验在 `WebFavorites`）。
  Future<void> setFavoritesJson(String json) async {
    if (_favoritesJson == json) return;
    _favoritesJson = json;
    notifyListeners();
    await AppStore.instance.set(keyFavorites, json);
  }

  /// 保存用户脚本开关（逗号分隔 id；空集落 `-`，见 [injectNoneMarker]）。
  Future<void> setInjectScriptsRaw(String raw) async {
    if (_injectScripts == raw) return;
    _injectScripts = raw;
    notifyListeners();
    await AppStore.instance.set(keyInjectScripts, raw);
  }

  /// 只读快照，便于测试与日志。
  @visibleForTesting
  void debugReset() {
    _uaMode = UaPresets.defaultMode;
    _uaPresetId = '';
    _assumeLoggedIn = true;
    _uniqueId = '';
    _themeMode = ThemeMode.system;
    _loaded = false;
    _versionInfo = UaVersionInfo.empty;
    _autoVersionCheck = true;
    _refreshingVersions = false;
    _injectScripts = '';
  }
}