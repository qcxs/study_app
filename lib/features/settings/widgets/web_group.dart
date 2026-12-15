import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/ua/ua_algorithm.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/features/account/web_login_page.dart';
import 'package:study_app/features/settings/widgets/settings_shell.dart';
import 'package:study_app/features/console/web_console_page.dart';

/// 网页与考试：原「考试」tab 的专属设置全部搬到这里 —— 考试就是网页，只需要地址 + UA + 桥。
class WebGroup extends StatelessWidget {
  const WebGroup({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (BuildContext context, Widget? child) {
        final String currentUa = AppSettings.instance.resolveUserAgent();
        return Column(
          children: <Widget>[
            SectionCard(
              icon: Icons.vpn_key_outlined,
              title: '登录态',
              subtitle: '把别处已有的 cookie 粘进来就能免登录；也能从当前网页读回、或清空退出。',
              children: <Widget>[
                KvRow('当前', Account.instance.describe(), labelWidth: 44),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <Widget>[
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.vpn_key_outlined, size: 16),
                      label: const Text('Cookie 登录（粘贴）'),
                      onPressed: () => settingsCookieLogin(context),
                    ),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.download_outlined, size: 16),
                      label: const Text('从网页读取'),
                      onPressed: () => _captureSession(context),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.logout, size: 16),
                      label: const Text('清空全部账号'),
                      onPressed: () => _clearSession(context),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '粘贴格式：`k=v; k2=v2`（浏览器 DevTools → Network → 请求头 Cookie 原样）。'
                  'agent 也可以直接调桥 op `host.cookie.set` 注入。',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.45,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            SectionCard(
              icon: Icons.open_in_new,
              title: '网页',
              subtitle: '默认首页 i.chaoxing.com —— 考试、课程、作业都从首页进；'
                  '网页调试走 WebView2 CDP（9223）。',
              children: <Widget>[
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <Widget>[
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.web, size: 16),
                      label: const Text('打开网页控制台'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const WebConsolePage(title: '网页控制台'),
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.login, size: 16),
                      label: const Text('账号登录（网页 + 读 cookie）'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const WebLoginPage(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '当前 UA 是否需要 native 签名：'
                  '${UaAlgorithm.signatureRequired(currentUa) ? '需要（agentCode ≥ 340）' : '不需要（agentCode < 340）'}',
                  style: const TextStyle(fontSize: 11, height: 1.45),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _captureSession(BuildContext context) async {
    final String c = await Account.instance.captureFromWebView();
    if (!context.mounted) return;
    if (c.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没读到 cookie：先在网页里登录成功，或直接粘一条（Cookie 登录）')),
      );
      return;
    }
    final SsoBootstrapResult sso = await refreshSsoCredential();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已保存 · ${Account.instance.describe()}；${sso.message}')),
    );
  }

  Future<void> _clearSession(BuildContext context) async {
    await Account.instance.clear();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清空全部账号（cookie 文件与 WebView cookie 一起清了）')),
    );
  }
}
