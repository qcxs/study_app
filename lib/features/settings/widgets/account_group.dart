import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:study_app/app/app_navigator.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/sign/sign_device_code.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/core/ui/user_avatar.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/features/account/account_switcher_dialog.dart';
import 'package:study_app/features/account/login_page.dart';
import 'package:study_app/features/settings/widgets/settings_shell.dart';
import 'package:study_app/features/console/web_console_page.dart';

/// 已登录账号：头像 + 昵称 + 学校 + uid，外加考试端签名凭据（SSO）状态。
///
/// 资料来自「网页推上来」（`host.user.update`，见 core/user_profile.dart）：
/// 学习通没有可用的取资料接口，只能靠页面 DOM；这里给一个手动刷新入口，
/// 也会提示"打开一次个人空间就能刷新"。
class AccountGroup extends StatefulWidget {
  const AccountGroup({super.key});

  @override
  State<AccountGroup> createState() => _AccountGroupState();
}

class _AccountGroupState extends State<AccountGroup> {
  bool _busy = false;

  Future<void> _refreshSso() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final SsoBootstrapResult r = await refreshSsoCredential();
      if (mounted) settingsToast(context, r.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyDeviceCode() async {
    final String code = Account.instance.signDeviceCode;
    if (code.isEmpty) {
      settingsToast(context, '当前账号还没有设备码');
      return;
    }
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) settingsToast(context, '已复制签到设备码');
  }

  Future<void> _regenerateDeviceCode() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        title: const Text('重新生成签到设备码？'),
        content: const Text(
          '服务端用它判断「同一设备」：同一个签到活动，同一台设备只能签一次。\n\n'
          '重新生成后，本账号会被当成一台新设备；不同账号必须使用不同设备码。',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('重新生成')),
        ],
      ),
    );
    if (ok != true) return;
    await Account.instance.regenerateSignDeviceCode();
    if (mounted) {
      settingsToast(
        context,
        '已重新生成：${SignDeviceCode.masked(Account.instance.signDeviceCode)}',
      );
    }
  }

  Future<void> _editSignPhotoPath() async {
    final TextEditingController ctrl =
        TextEditingController(text: AppSettings.instance.signPhotoPath);
    final String? path = await showDialog<String>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        title: const Text('默认签到照片'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text('拍照签到时会弹窗让你选择；这里设置的路径会作为「使用已设置的照片」选项。留空则不出现该选项。'),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              minLines: 1,
              maxLines: 3,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
                hintText: '例如 C:\\Users\\me\\Pictures\\sign.jpg',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('保存')),
        ],
      ),
    );
    ctrl.dispose();
    if (path == null) return;
    await AppSettings.instance.setSignPhotoPath(path);
    if (mounted) {
      settingsToast(
        context,
        path.trim().isEmpty ? '已清空签到照片' : '已保存签到照片路径',
      );
    }
  }

  Future<void> _editDeviceCode() async {
    final TextEditingController ctrl =
        TextEditingController(text: Account.instance.signDeviceCode);
    String? error;
    final String? input = await showDialog<String>(
      context: context,
      builder: (BuildContext c) => StatefulBuilder(
        builder: (BuildContext c, StateSetter setDialogState) => AlertDialog(
          title: const Text('签到设备码'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('可填 44 位 Base64，或 16/32 位 hex 种子（hex 会自动按 AES-128-ECB 加密）。'),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                minLines: 1,
                maxLines: 3,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  isDense: true,
                  hintText: 'Base64 或 hex',
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final String? code = SignDeviceCode.normalize(ctrl.text);
                if (code == null) {
                  setDialogState(
                      () => error = '格式不对：需要 Base64（32 字节）或 16/32 位 hex');
                  return;
                }
                Navigator.pop(c, code);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (input == null) return;

    final bool duplicated = Account.instance.accounts.any(
      (e) => e.uid != Account.instance.uid && e.signDeviceCode == input,
    );
    if (duplicated && mounted) {
      final bool? go = await showDialog<bool>(
        context: context,
        builder: (BuildContext c) => AlertDialog(
          title: const Text('这个设备码已被其它账号使用'),
          content: const Text('服务端会把两个账号认成同一台设备，可能导致签到被拒。仍要保存吗？'),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('仍要保存')),
          ],
        ),
      );
      if (go != true) return;
    }

    final bool ok = await Account.instance.setSignDeviceCode(input);
    if (mounted) {
      settingsToast(context, ok ? '已保存签到设备码' : '保存失败：格式不对');
    }
  }

  @override
  Widget build(BuildContext context) {
    final UserProfileStore store = UserProfileStore.instance;
    final AppSettings settings = AppSettings.instance;
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[store, settings, Account.instance]),
      builder: (BuildContext context, Widget? child) {
        final UserProfile p = store.profile;
        final bool loggedIn = Account.instance.loggedIn;
        final String uid = p.uid.isNotEmpty ? p.uid : Account.instance.uid;
        final int accountCount = Account.instance.accounts.length;
        return SectionCard(
          icon: Icons.account_circle_outlined,
          title: loggedIn ? '已登录' : '未登录',
          subtitle: '支持多账号：按 uid 去重保存，切换账号会同时切换 cookie 与 SSO 凭据。',
          children: <Widget>[
            UserBadge(
              trailing: IconButton(
                tooltip: '刷新资料（需网页里已登录）',
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: () async {
                  await store.syncUid();
                  if (context.mounted) {
                    settingsToast(
                        context, '已按当前登录态刷新；昵称/头像需页面里抓一次（打开个人空间）');
                  }
                },
              ),
            ),
            const SizedBox(height: 4),
            if (p.name.isNotEmpty) KvRow('昵称', p.name, labelWidth: 44),
            if (p.school.isNotEmpty) KvRow('单位', p.school, labelWidth: 44),
            if (uid.isNotEmpty) KvRow('uid', uid, mono: true, labelWidth: 44),
            KvRow('保存账号', '$accountCount 个', labelWidth: 56),
            if (p.updatedAt > 0)
              KvRow('更新于', _fmtTime(p.updatedAt), labelWidth: 44),
            KvRow(
              '签名凭据',
              Account.instance.hasSsoCredential
                  ? '已就绪 ${_masked(Account.instance.ssoCid)} · ${_fmtTime(Account.instance.ssoAt)}'
                  : '未取（考试端进不去）',
              labelWidth: 56,
            ),
            if (loggedIn)
              KvRow(
                '设备码',
                Account.instance.signDeviceCode.isEmpty
                    ? '未生成'
                    : SignDeviceCode.masked(Account.instance.signDeviceCode),
                mono: true,
                labelWidth: 56,
              ),
            if (loggedIn)
              KvRow(
                '默认照片',
                settings.signPhotoPath.isEmpty
                    ? '未设置（签到时可临时选择）'
                    : _shortPath(settings.signPhotoPath),
                mono: true,
                labelWidth: 56,
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                FilledButton.tonalIcon(
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.vpn_key, size: 16),
                  label: const Text('刷新签名凭据'),
                  onPressed: _busy ? null : _refreshSso,
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.login, size: 16),
                  label: const Text('登录 / 添加账号'),
                  onPressed: () => LoginPage.open(context),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.manage_accounts_outlined, size: 16),
                  label: const Text('切换 / 删除账号'),
                  onPressed: () => showAccountSwitcher(context),
                ),
                if (loggedIn) ...<Widget>[
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.fingerprint, size: 16),
                    label: const Text('设备码'),
                    onPressed: _editDeviceCode,
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.casino_outlined, size: 16),
                    label: const Text('重新随机'),
                    onPressed: _regenerateDeviceCode,
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('复制'),
                    onPressed: _copyDeviceCode,
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.photo_camera_outlined, size: 16),
                    label: const Text('默认照片'),
                    onPressed: _editSignPhotoPath,
                  ),
                ],
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.public, size: 16),
                  label: const Text('打开个人空间'),
                  onPressed: () {
                    AppNavigator.push<void>(WebConsolePage(
                      title: '个人空间',
                      initialUrl: 'https://i.chaoxing.com/base',
                    ));
                  },
                ),
                TextButton.icon(
                  icon: const Icon(Icons.vpn_key_outlined, size: 16),
                  label: const Text('Cookie 登录'),
                  onPressed: () => settingsCookieLogin(context),
                ),
                TextButton.icon(
                  icon: Icon(Icons.logout, size: 16, color: cs.error),
                  label: Text('退出当前账号', style: TextStyle(color: cs.error)),
                  onPressed: () async {
                    final bool ok = await Account.instance.logoutCurrent();
                    if (!context.mounted) return;
                    settingsToast(
                      context,
                      !ok
                          ? '当前没有登录'
                          : Account.instance.loggedIn
                              ? '已退出，当前账号：${Account.instance.activeName}'
                              : '已退出登录',
                    );
                  },
                ),
              ],
            ),
            Text(
              '说明：头像地址由 uid 推导（photo.chaoxing.com/p/<uid>_120）；昵称/单位要靠页面推送。'
              '签名凭据（cxcid/cxSecret）按账号保存，切换账号时自动带出；换号后也可手动刷新。'
              '签到设备码按账号保存：同账号固定、不同账号各不相同（服务端据此判“同一设备”）。',
              style: TextStyle(fontSize: 11, height: 1.45, color: cs.onSurfaceVariant),
            ),
          ],
        );
      },
    );
  }

  static String _masked(String cid) =>
      cid.length <= 8 ? cid : '…${cid.substring(cid.length - 8)}';

  static String _shortPath(String p) =>
      p.length <= 42 ? p : '…${p.substring(p.length - 40)}';

  static String _fmtTime(int ms) {
    final DateTime t = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}
