import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/api/sso_client.dart';
import 'package:study_app/core/model/user_profile.dart';

/// 用当前登录态跑一次 SSO，换回考试端签名要用的 `cxcid` / `cxSecret`。
///
/// 触发点：登录读回 cookie 后自动跑；设置 → 账号里也有手动入口。
/// 约束（见 `core/sso_client.dart`）：必须用**当前会话**的 cookie，换会话要重跑。
class SsoBootstrapResult {
  const SsoBootstrapResult({required this.ok, required this.message});

  final bool ok;
  final String message;
}

Future<SsoBootstrapResult> refreshSsoCredential() async {
  final AppSettings settings = AppSettings.instance;
  final Account account = Account.instance;
  if (!account.loggedIn) {
    return const SsoBootstrapResult(ok: false, message: '没有登录态，先登录再取');
  }
  final SsoLoginResult res = await SsoClient.login(
    cookie: account.cookie,
    userAgent: settings.buildMobileAppUa(),
    deviceId: settings.uniqueId,
    appVer: settings.apkVersionForUa,
  );
  final SsoCredential? cred = res.credential;
  if (!res.ok || cred == null) {
    return SsoBootstrapResult(ok: false, message: '取签名凭据失败：${res.error ?? '未知错误'}');
  }
  // SSO 可能刷新 sso_t / sso_v 等，合并回会话（同时写回 WebView 的 CookieManager）。
  if (res.cookies.isNotEmpty) {
    await account.inject(res.cookies.join('; '));
  }
  // 按账号保存：切号时由 Account 自动带出对应凭据。
  await account.setSsoCredential(
    cid: cred.cid,
    sc: cred.sc,
    atMs: cred.issuedAtMs,
  );
  // SSO 响应本身带用户资料（姓名/头像/学校/学号/单位），比抓 DOM 更稳。
  if (res.profile != null) {
    await UserProfileStore.instance.apply(res.profile!);
  }
  return SsoBootstrapResult(ok: true, message: '已更新签名凭据（${cred.maskedCid}）');
}
