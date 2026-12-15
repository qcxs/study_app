import 'package:flutter/material.dart';

import 'package:study_app/bridge/bridge_handlers.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ui/ui_kit.dart';

/// 桥行为：宿主对页面 CLIENT_* 通知的应答策略。
class BridgeGroup extends StatelessWidget {
  const BridgeGroup({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (BuildContext context, Widget? child) {
        final AppSettings s = AppSettings.instance;
        return SectionCard(
          icon: Icons.cable,
          title: '注入脚本行为',
          children: <Widget>[
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('向页面回答「已登录」', style: TextStyle(fontSize: 13)),
              subtitle: const Text(
                '登录确认页（toauthlogin）点了「登录」后会 bind CLIENT_LOGIN_STATUS，'
                '等 native 推 {status:1} 才 POST /authlogin；关掉则推 0。',
                style: TextStyle(fontSize: 11, height: 1.4),
              ),
              value: s.assumeLoggedIn,
              onChanged: s.setAssumeLoggedIn,
            ),
            const Divider(),
            const Text(
              '其它开关（伪装设备指纹 / 吞掉切屏事件 / 解除复制限制 / 遮蔽自动化特征）'
              '属于「单次验证」参数，放在网页控制台的「桥设置」里，改完重载即生效。',
              style: TextStyle(fontSize: 11, height: 1.45),
            ),
            const Divider(),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '宿主会主动处理的 CLIENT_* 通知（共 ${kHandledNotifications.length} 项）',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const Icon(Icons.expand_more, size: 18),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: <Widget>[
                for (final String n in kHandledNotifications)
                  StatusChip(
                    text: n.replaceFirst('CLIENT_', ''),
                    color: Theme.of(context).colorScheme.tertiary,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '未登记的通知按官方语义回 {protocolUnavailable:1}（页面自己降级），'
              '只做本地动作的协议不回包。user.info 按实际 cookie 回答 uid/name。',
              style: TextStyle(
                fontSize: 11,
                height: 1.45,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        );
      },
    );
  }
}
