import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:study_app/core/auth/account_storage.dart';
import 'package:study_app/core/auth/cookie_codec.dart';
import 'package:study_app/core/model/account_entry.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/platform/native_channel.dart';
import 'package:study_app/core/sign/sign_device_code.dart';
import 'package:study_app/web/active_web_hosts.dart';
import 'package:study_app/web/web_host.dart';

/// 「Cookie 登录」的结果：是否成功、识别出的 uid、是否新增账号。
class CookieLoginResult {
  const CookieLoginResult({
    required this.ok,
    this.uid = '',
    this.added = false,
    this.message = '',
  });

  final bool ok;
  final String uid;
  final bool added;
  final String message;
}

/// 账号会话：**多账号列表 + 当前活跃账号**，全 App 复用同一份 cookie。
///
/// 存储：
///   * `study_app.db` 的 `kv` store：`account.list`（JSON 数组）+ `account.active`（uid）；
///   * `cx_session.json` 只作为当前会话的镜像（兼容外部脚本），
///     首次启动若发现旧文件会迁移成一个账号。
///
/// 语义：
///   * 「当前账号」= [accounts] 里 [activeUid] 指向的那一条；
///   * 登录（网页读回 / Cookie 粘贴 / 桥注入）一律按 **uid 去重**：同 uid 更新 cookie，
///     不新增重复账号；
///   * 切号 / 退出当前账号会同步替换 WebView 的 cookie，并把该账号的 SSO 凭据同步到设置层。
///
/// 是个 [ChangeNotifier]：登录/切号/退出后「课程」「我的」都要重新判断登录态。
class Account extends ChangeNotifier {
  Account._();

  static final Account instance = Account._();

  /// 账号列表（JSON 数组）与活跃 uid 的存储键。
  static const String keyList = 'account.list';
  static const String keyActive = 'account.active';

  List<AccountEntry> _accounts = <AccountEntry>[];
  String _activeUid = '';
  String _cookie = '';
  bool _loaded = false;

  /// 账号资料变更计数：只影响账号/资料展示，**不触发课程刷新**。
  final ValueNotifier<int> profileRevision = ValueNotifier<int>(0);

  List<AccountEntry> get accounts => List<AccountEntry>.unmodifiable(_accounts);

  int get activeIndex =>
      _activeUid.isEmpty ? -1 : _accounts.indexWhere((AccountEntry e) => e.uid == _activeUid);

  AccountEntry? get activeEntry {
    final int i = activeIndex;
    return i >= 0 ? _accounts[i] : null;
  }

  String get activeUid => _activeUid;

  String get cookie => _cookie;

  bool get loggedIn => _cookie.contains('_uid=');

  String get uid {
    final String fromCookie = uidFromCookie(_cookie);
    return fromCookie.isNotEmpty ? fromCookie : (activeEntry?.uid ?? '');
  }

  String get activeName => activeEntry?.displayName ?? '';

  bool get hasSsoCredential => activeEntry?.hasSso ?? false;

  String get ssoCid => activeEntry?.ssoCid ?? '';

  String get ssoSecret => activeEntry?.ssoSecret ?? '';

  int get ssoAt => activeEntry?.ssoAt ?? 0;

  /// 当前账号的签到设备码（Base64）；未登录/旧数据为空。
  ///
  /// 正常路径下不会为空：新账号在落库时就生成，旧账号在 [load] 时补齐。
  String get signDeviceCode => activeEntry?.signDeviceCode ?? '';

  String describe() {
    final int n = _cookie.split(';').where((String s) => s.contains('=')).length;
    if (!loggedIn) {
      return _accounts.isEmpty ? '未登录' : '未登录（已保存 ${_accounts.length} 个账号）';
    }
    final String name = activeName.isEmpty ? 'uid=$uid' : '$activeName（uid=$uid）';
    return '已登录 $name，cookie 字段 $n 个，共 ${_accounts.length} 个账号';
  }

  /// 按 uid 找账号。
  AccountEntry? findByUid(String uid) {
    final int i = _indexOf(uid);
    return i >= 0 ? _accounts[i] : null;
  }

  int _indexOf(String uid) =>
      uid.isEmpty ? -1 : _accounts.indexWhere((AccountEntry e) => e.uid == uid);

  // ---------------------------------------------------------------------------
  // 启动 / 迁移
  // ---------------------------------------------------------------------------

  /// 冷启动调用：读账号列表 → 恢复活跃账号 → 写回 CookieManager。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final String raw = AppStore.instance.getString(keyList, '');
      if (raw.isNotEmpty) {
        final Object? obj = jsonDecode(raw);
        if (obj is List) {
          for (final Object? item in obj) {
            if (item is! Map) continue;
            AccountEntry e = AccountEntry.fromJson(item);
            if (e.uid.isEmpty) continue;
            // 旧的落盘数据里可能混着重复字段（同名 cookie 被 host-only 与父域
            // 两份读回），载入时先归一化一次。
            final String clean = CookieCodec.normalize(e.cookie);
            if (clean != e.cookie) e = e.copyWith(cookie: clean);
            _accounts.add(e);
          }
        }
      }
      if (_accounts.isEmpty) await _migrateLegacySession();

      String active = AppStore.instance.getString(keyActive, '');
      if (_indexOf(active) < 0) {
        active = _accounts.isEmpty ? '' : _accounts.last.uid;
      }
      _activeUid = active;
      if (active.isNotEmpty) _cookie = findByUid(active)?.cookie ?? '';

      await _ensureSignDeviceCodes();
      await _syncSsoToSettings();
      if (_cookie.isNotEmpty) await _injectAll();
    } catch (e) {
      debugPrint('Account.load failed: $e');
    }
    notifyListeners();
  }

  /// 把旧版 `cx_session.json` 里的一条 cookie 迁移成第一个账号。
  Future<void> _migrateLegacySession() async {
    try {
      final String? legacy = await AccountStorage.readLegacyCookie();
      if (legacy == null) return;
      final String cookie = legacy;
      final String uid = uidFromCookie(cookie);
      if (uid.isEmpty) return;
      final AppSettings s = AppSettings.instance;
      final int now = DateTime.now().millisecondsSinceEpoch;
      _accounts.add(AccountEntry(
        uid: uid,
        name: CookieCodec.displayNameOf(cookie),
        cookie: cookie,
        // 旧版全局 SSO 凭据迁移到当前账号上。
        ssoCid: s.ssoCid,
        ssoSecret: s.ssoSecret,
        ssoAt: s.ssoAt,
        signDeviceCode: SignDeviceCode.random(),
        savedAt: now,
        lastUsedAt: now,
      ));
      _activeUid = uid;
    } catch (e) {
      debugPrint('Account._migrateLegacySession failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // 登录 / 更新
  // ---------------------------------------------------------------------------

  /// 保存当前会话（网页读回 / 自动捕获 / 自动落盘）。
  ///
  /// 有 `_uid` → 按 uid 去重写入账号列表并设为活跃；没有 `_uid` 只更新内存会话。
  /// 同 uid 时与现有会话**合并**（新值覆盖同名项，其余保留），避免只读到某一个
  /// 域的 cookie 时把其它域已有的登录字段冲掉。
  /// 返回是否**新增**了账号（同 uid 更新返回 false）。
  Future<bool> save(String cookie) async {
    final String normalized = CookieCodec.normalize(cookie);
    if (normalized.isEmpty) return false;
    final String uid = uidFromCookie(normalized);
    if (uid.isEmpty) {
      if (normalized == _cookie) return false;
      _cookie = normalized;
      return false;
    }
    String merged = normalized;
    if (_cookie.isNotEmpty && uidFromCookie(_cookie) == uid) {
      merged = CookieCodec.merge(_cookie, normalized);
    }
    return _upsert(uid, merged, name: _cookieName(merged));
  }

  /// Cookie 登录：用一段外部 cookie **替换**当前会话（不是合并）。
  ///
  /// 和 [save] 的区别：这里会先清掉 WebView 里的旧 cookie，避免两个账号的
  /// `_uid/vc3/p_auth_token` 混在一起；保存仍按 uid 去重。
  Future<CookieLoginResult> loginWithCookie(String raw) async {
    final Map<String, String> fields = parseCookieHeader(raw);
    if (fields.isEmpty) {
      return const CookieLoginResult(ok: false, message: '没解析出 k=v');
    }
    final String uid = uidFromCookie(raw);
    if (uid.isEmpty) {
      return const CookieLoginResult(
        ok: false,
        message: 'cookie 里没有 _uid，无法识别账号',
      );
    }
    await _clearWebCookies();
    final String normalized = CookieCodec.normalize(raw);
    final bool added = await _upsert(uid, normalized, name: _cookieName(normalized));
    return CookieLoginResult(
      ok: true,
      uid: uid,
      added: added,
      message: added ? '已添加账号' : '已更新账号',
    );
  }

  Future<bool> _upsert(String uid, String cookie, {String? name}) async {
    final String cleanCookie = CookieCodec.normalize(cookie);
    final int idx = _indexOf(uid);
    final int now = DateTime.now().millisecondsSinceEpoch;
    final bool added = idx < 0;
    final String cleanName = (name ?? '').trim();

    if (added) {
      _accounts.add(AccountEntry(
        uid: uid,
        name: cleanName,
        cookie: cleanCookie,
        signDeviceCode: SignDeviceCode.random(),
        savedAt: now,
        lastUsedAt: now,
      ));
    } else {
      final AccountEntry old = _accounts[idx];
      _accounts[idx] = old.copyWith(
        cookie: cleanCookie,
        name: cleanName.isNotEmpty ? cleanName : old.name,
        lastUsedAt: now,
        expired: false,
      );
    }

    final bool activeChanged = _activeUid != uid;
    _activeUid = uid;
    _cookie = cleanCookie;
    if (activeChanged) await _syncSsoToSettings();
    await _persist();
    await _injectAll();
    if (activeChanged) profileRevision.value++;
    notifyListeners();
    return added;
  }

  /// SSO 响应里的 `Set-Cookie` 合并进当前会话（不换账号）。
  ///
  /// 不 notifyListeners：只刷新了 `sso_t/sso_v` 之类的会话字段，
  /// 没必要让课程列表重新打网络。
  Future<int> inject(String raw) async {
    final Map<String, String> incoming = parseCookieHeader(raw);
    if (incoming.isEmpty) return 0;
    final bool wasLoggedIn = loggedIn;
    _cookie = CookieCodec.merge(
      _cookie,
      incoming.entries
          .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
          .join('; '),
    );
    final int idx = activeIndex;
    if (idx >= 0) {
      _accounts[idx] = _accounts[idx].copyWith(cookie: _cookie);
      await _persist();
    }
    await _injectAll();
    if (wasLoggedIn != loggedIn) notifyListeners();
    return incoming.length;
  }

  // ---------------------------------------------------------------------------
  // 切换 / 退出
  // ---------------------------------------------------------------------------

  /// 切换到指定 uid。返回是否成功。
  Future<bool> switchTo(String uid) async {
    final int idx = _indexOf(uid);
    if (idx < 0) return false;
    if (uid == _activeUid) return true;
    final AccountEntry entry = _accounts[idx].copyWith(
      lastUsedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _accounts[idx] = entry;

    _activeUid = uid;
    _cookie = entry.cookie;
    await _syncSsoToSettings(entry);
    await _persist();
    await _replaceWebCookies();
    profileRevision.value++;
    notifyListeners();
    return true;
  }

  /// 退出当前账号：删掉它的保存记录，还有别的账号就自动切过去。
  Future<bool> logoutCurrent() async {
    final int idx = activeIndex;
    if (idx < 0) return false;

    _accounts.removeAt(idx);
    if (_accounts.isEmpty) {
      _activeUid = '';
      _cookie = '';
      await _clearWebCookies();
      await _syncSsoToSettings(null);
    } else {
      final int next = idx.clamp(0, _accounts.length - 1);
      final AccountEntry entry = _accounts[next];
      _activeUid = entry.uid;
      _cookie = entry.cookie;
      await _syncSsoToSettings(entry);
      await _replaceWebCookies();
    }

    await _persist();
    profileRevision.value++;
    notifyListeners();
    return true;
  }

  /// 删除指定账号；删的是当前账号时等价于 [logoutCurrent]。
  Future<bool> remove(String uid) async {
    if (uid == _activeUid) return logoutCurrent();
    final int idx = _indexOf(uid);
    if (idx < 0) return false;
    _accounts.removeAt(idx);
    await _persist();
    notifyListeners();
    return true;
  }

  /// 清空全部账号与登录态（设置里的「清空登录态」）。
  Future<void> clear() async {
    _accounts = <AccountEntry>[];
    _activeUid = '';
    _cookie = '';
    await _clearWebCookies();
    await _syncSsoToSettings(null);
    await _persist();
    profileRevision.value++;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 资料与签名凭据（按账号隔离）
  // ---------------------------------------------------------------------------

  /// 更新当前账号的资料（`UserProfileStore` 调；空值不覆盖）。
  Future<void> updateActiveProfile({
    String? name,
    String? avatar,
    String? school,
    String? uname,
    String? fid,
  }) async {
    final int idx = activeIndex;
    if (idx < 0) return;
    final AccountEntry old = _accounts[idx];
    final int now = DateTime.now().millisecondsSinceEpoch;
    final AccountEntry next = old.copyWith(
      name: (name ?? '').trim().isNotEmpty ? name!.trim() : old.name,
      avatar: (avatar ?? '').trim().isNotEmpty ? avatar!.trim() : old.avatar,
      school: (school ?? '').trim().isNotEmpty ? school!.trim() : old.school,
      uname: (uname ?? '').trim().isNotEmpty ? uname!.trim() : old.uname,
      fid: (fid ?? '').trim().isNotEmpty ? fid!.trim() : old.fid,
      profileUpdatedAt: now,
    );
    if (next.toJson().toString() == old.toJson().toString()) return;
    _accounts[idx] = next;
    await _persist();
    profileRevision.value++;
  }

  /// 清掉当前账号的资料（退出登录 / 换号时用）。
  Future<void> clearActiveProfile() async {
    final int idx = activeIndex;
    if (idx < 0) return;
    _accounts[idx] = _accounts[idx].withoutProfile();
    await _persist();
    profileRevision.value++;
  }

  /// 记录当前账号的 SSO 签名凭据（同时同步到设置层给宿主配置用）。
  Future<void> setSsoCredential({
    required String cid,
    required String sc,
    required int atMs,
  }) async {
    final int idx = activeIndex;
    if (idx >= 0) {
      _accounts[idx] = _accounts[idx].copyWith(
        ssoCid: cid,
        ssoSecret: sc,
        ssoAt: atMs,
      );
      await _persist();
    }
    await AppSettings.instance.setSsoCredential(cid: cid, sc: sc, atMs: atMs);
  }

  /// 清掉当前账号的 SSO 凭据。
  Future<void> clearSsoCredential() async {
    final int idx = activeIndex;
    if (idx >= 0) {
      _accounts[idx] = _accounts[idx].copyWith(
        ssoCid: '',
        ssoSecret: '',
        ssoAt: 0,
      );
      await _persist();
    }
    await AppSettings.instance.clearSsoCredential();
  }

  // ---------------------------------------------------------------------------
  // 签到设备码（按账号）
  // ---------------------------------------------------------------------------

  /// 修改当前账号的签到设备码。输入可为 Base64 或 16/32 位 hex；非法返回 false。
  Future<bool> setSignDeviceCode(String raw) async {
    final int idx = activeIndex;
    final String? code = SignDeviceCode.normalize(raw);
    if (idx < 0 || code == null) return false;
    _accounts[idx] = _accounts[idx].copyWith(signDeviceCode: code);
    await _persist();
    notifyListeners();
    return true;
  }

  /// 给当前账号重新随机一个设备码，返回新值。
  Future<String> regenerateSignDeviceCode() async {
    final String code = SignDeviceCode.random();
    final int idx = activeIndex;
    if (idx >= 0) {
      _accounts[idx] = _accounts[idx].copyWith(signDeviceCode: code);
      await _persist();
      notifyListeners();
    }
    return code;
  }

  /// 旧数据补齐：所有缺 deviceCode 的账号各生成一个并落盘。
  Future<void> _ensureSignDeviceCodes() async {
    bool changed = false;
    for (int i = 0; i < _accounts.length; i++) {
      if (_accounts[i].signDeviceCode.isNotEmpty) continue;
      _accounts[i] = _accounts[i].copyWith(signDeviceCode: SignDeviceCode.random());
      changed = true;
    }
    if (changed) await _persist();
  }

  /// 把活跃账号的 SSO 凭据同步到 [AppSettings]（`HostConfig` 从这里取）。
  Future<void> _syncSsoToSettings([AccountEntry? entry]) async {    final AppSettings s = AppSettings.instance;
    final AccountEntry? target = entry ?? activeEntry;
    if (target == null || !target.hasSso) {
      await s.clearSsoCredential();
      return;
    }
    if (s.ssoCid == target.ssoCid &&
        s.ssoSecret == target.ssoSecret &&
        s.ssoAt == target.ssoAt) {
      return;
    }
    await s.setSsoCredential(
      cid: target.ssoCid,
      sc: target.ssoSecret,
      atMs: target.ssoAt,
    );
  }

  // ---------------------------------------------------------------------------
  // WebView cookie
  // ---------------------------------------------------------------------------

  /// 会话相关的几个域都要写一遍，否则 tab 之间不共享。
  static const List<String> cookieUrls = CookieCodec.cookieUrls;

  /// 解析 `k=v; k2=v2`：容忍多余分号、空白、结尾 `;`，值里允许再出现 `=`（base64）。
  static Map<String, String> parseCookieHeader(String raw) =>
      CookieCodec.parseHeader(raw);

  /// 取 cookie 里某个键的值（没有返回 null）。
  static String? cookieValue(String cookie, String key) =>
      CookieCodec.value(cookie, key);

  /// 从 cookie 里取 `_uid`（学习通登录态的唯一标识）。
  static String uidFromCookie(String cookie) => CookieCodec.uidFromCookie(cookie);

  String _cookieName(String cookie) => CookieCodec.displayNameOf(cookie);

  /// 把当前会话 cookie 写进 WebView（同一份 cookie 只写父域 `.chaoxing.com`）。
  ///
  /// 写入顺序：测试/调用方覆盖的 [cookieWriter] → 当前活动网页宿主（跨平台、含
  /// HttpOnly）→ Android 原生 CookieManager（带 `Domain=.chaoxing.com`）。
  /// 只写一次：各宿主都会把 cookie 落到父域，所有 `*.chaoxing.com` 子域共享，
  /// 不再对 5 个域名各写一遍（那是"父域 + host-only 两份同名 cookie"的来源）。
  Future<void> _injectAll() async {
    final String normalized = CookieCodec.normalize(_cookie);
    if (normalized.isEmpty) return;
    final String url = cookieUrls.first;
    final Future<void> Function(String url, String cookie)? writer = cookieWriter;
    if (writer != null) {
      await writer(url, normalized);
    } else {
      await _writeWebCookie(url, normalized);
    }
    await NativeChannel.flush();
  }

  /// 写进当前活动 WebView（没有页面时退回原生通道）。
  Future<void> _writeWebCookie(String url, String cookie) async {
    final WebHost? host = ActiveWebHosts.current;
    if (host != null) {
      try {
        await host.setCookie(url, cookie);
        return;
      } catch (e) {
        debugPrint('Account._writeWebCookie failed: $e');
      }
    }
    await NativeChannel.writeCookie(url, cookie, domain: '.chaoxing.com');
  }

  /// 切号时先清旧 cookie 再写新会话，避免两个账号的字段混在一起。
  Future<void> _replaceWebCookies() async {
    await _clearWebCookies();
    await _injectAll();
  }

  /// 清掉超星各域在 WebView 里的 cookie（切号 / 退出 / 重新登录时用）。
  ///
  /// 没有活动页面时：Android 走原生 CookieManager 按域名清理（父域与 host-only
  /// 两种形态都清），Windows 没活动页面则清不到 —— 由下次打开页面时
  /// 的"身份不一致先清再写"兜底。
  Future<void> _clearWebCookies() async {
    final Future<void> Function()? clearer = cookieClearer;
    if (clearer != null) {
      try {
        await clearer();
      } catch (e) {
        debugPrint('Account._clearWebCookies failed: $e');
      }
      return;
    }
    final WebHost? host = ActiveWebHosts.current;
    if (host != null) {
      try {
        await host.clearCookiesForUrls(CookieCodec.cookieUrls);
      } catch (e) {
        debugPrint('Account._clearWebCookies failed: $e');
      }
      return;
    }
    await NativeChannel.clearCookies(CookieCodec.cookieUrls, domain: '.chaoxing.com');
  }

  /// 读某个 url 适用的 cookie（含 HttpOnly）：覆盖钩子 → 活动宿主 → 原生通道。
  static Future<String> readCookiesForUrl(String url) async {
    final Future<String> Function(String url)? reader = cookieReader;
    if (reader != null) return reader(url);
    final WebHost? host = ActiveWebHosts.current;
    if (host != null) {
      try {
        return await host.readCookies(url);
      } catch (_) {
        return '';
      }
    }
    return NativeChannel.readCookie(url);
  }

  /// 只读：把当前 WebView 各域的 cookie 合并成一条串（按名去重），**不保存**。
  ///
  /// [captureFromWebView] 用它；登录页的轮询也用它先判断有没有 `_uid`，
  /// 避免把未登录的临时 cookie 写进会话。
  Future<String> readWebViewCookie() async {
    final Map<String, String> merged = <String, String>{};
    for (final String url in cookieUrls) {
      final String c = await readCookiesForUrl(url);
      if (c.isEmpty) continue;
      for (final String part in c.split(';')) {
        final String s = part.trim();
        final int eq = s.indexOf('=');
        if (eq <= 0) continue;
        merged[s.substring(0, eq).trim()] = s.substring(eq + 1).trim();
      }
    }
    if (merged.isEmpty) return '';
    return CookieCodec.normalize(
      merged.entries
          .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
          .join('; '),
    );
  }

  /// 从 WebView 的 CookieManager 读回各域 cookie 并合并保存。
  ///
  /// 默认读当前活动网页宿主：Android 走原生 CookieManager，Windows 走 WebView2
  /// —— 两者都能读 HttpOnly。
  Future<String> captureFromWebView() async {
    final String cookie = await readWebViewCookie();
    if (cookie.isNotEmpty) await save(cookie);
    return cookie;
  }

  /// 测试用 / 调用方覆盖的 cookie 读取器；为 null 时由活动 WebView 宿主提供。
  static Future<String> Function(String url)? cookieReader;

  /// 测试用 / 调用方覆盖的 cookie 写入口；为 null 时由活动 WebView 宿主提供。
  static Future<void> Function(String url, String cookie)? cookieWriter;

  /// 测试用 / 调用方覆盖的 cookie 清空钩子（只清超星各域）。
  static Future<void> Function()? cookieClearer;

  // ---------------------------------------------------------------------------
  // 持久化
  // ---------------------------------------------------------------------------

  Future<void> _persist() async {
    _cookie = CookieCodec.normalize(_cookie);
    for (int i = 0; i < _accounts.length; i++) {
      final String clean = CookieCodec.normalize(_accounts[i].cookie);
      if (clean != _accounts[i].cookie) {
        _accounts[i] = _accounts[i].copyWith(cookie: clean);
      }
    }
    await AppStore.instance.setAll(<String, Object?>{
      keyList: jsonEncode(_accounts.map((AccountEntry e) => e.toJson()).toList()),
      keyActive: _activeUid.isEmpty ? null : _activeUid,
    });
    await AccountStorage.mirrorLegacy(_cookie);
  }

  /// 测试用：清空内存与落盘账号（不碰 WebView）。
  @visibleForTesting
  Future<void> debugReset() async {
    _accounts = <AccountEntry>[];
    _activeUid = '';
    _cookie = '';
    _loaded = false;
    await AppStore.instance.setAll(<String, Object?>{
      keyList: null,
      keyActive: null,
    });
    profileRevision.value++;
  }

  /// 测试用：从落盘数据重新加载（模拟冷启动）。
  @visibleForTesting
  Future<void> debugReload() async {
    _accounts = <AccountEntry>[];
    _activeUid = '';
    _cookie = '';
    _loaded = false;
    await load();
  }
}
