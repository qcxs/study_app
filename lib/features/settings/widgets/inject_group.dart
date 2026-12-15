import 'package:flutter/material.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/inject/user_scripts.dart';

/// 用户脚本（`assets/inject/`）：可开关的页面补丁。
///
/// 与「桥行为」的分工：
///   * 桥 = 宿主能力，页面靠它认「官方客户端」，默认常开；
///   * 用户脚本 = 把页面的**前端限制/校验**在 document-start 拆掉，按需开。
///
/// 开关落盘在 [AppSettings]；改了之后当前页会**当场重新注入**（脚本都写成幂等的）。
class InjectGroup extends StatelessWidget {
  const InjectGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (BuildContext context, Widget? child) {
        final Set<String> enabled = UserScripts.enabledNow();
        return SectionCard(
          icon: Icons.extension_outlined,
          title: '注入脚本（用户脚本）',
          subtitle: '${enabled.length}/${UserScripts.all.length} 已启用',
          children: <Widget>[
            for (final UserScript s in UserScripts.all) ...<Widget>[
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(s.title, style: const TextStyle(fontSize: 13)),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        s.desc,
                        style: const TextStyle(fontSize: 11, height: 1.4),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${s.id} · 生效域名：'
                        '${s.hostSuffixes.isEmpty ? '全部' : s.hostSuffixes.map((String h) => '*.$h').join(' / ')}',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                value: enabled.contains(s.id),
                onChanged: (bool v) => UserScripts.setEnabled(s.id, v),
              ),
              if (s != UserScripts.all.last) const Divider(),
            ],
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                TextButton(
                  onPressed: UserScripts.resetEnabled,
                  child: const Text('恢复默认'),
                ),
                const Spacer(),
                Text(
                  '默认开：${UserScripts.defaults().length} 条',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
            Text(
              '注入时机是 document-start（早于页面自己的脚本），与桥脚本同一段拼装；'
              '脚本自带幂等哨兵，重复注入直接返回。开关改动会立刻对当前页生效，'
              '新页面加载也自动带上。',
              style: TextStyle(
                fontSize: 11,
                height: 1.45,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        );
      },
    );
  }
}