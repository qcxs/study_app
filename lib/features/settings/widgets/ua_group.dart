import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ua/ua_algorithm.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/core/api/version_watch.dart';
import 'package:study_app/features/settings/widgets/settings_shell.dart';

/// 客户端身份（UA）：两端二选一 / 预设 / agentCode / 版本跟随 / uniqueId。
///
/// 可选 **「手机端 / PC 端」两档**；首次启动按平台选一次并落盘
/// （桌面 → PC 端，手机 → 手机端）；不提供自定义 UA（与链接配不上会拿到错端页面）。
///
/// 切档**不会**改当前正在看的页面：UA 与链接是一对，必须一起切，
/// 所以新档位在**下一个打开的页面**生效（见 `core/cx_target.dart`）。
class UaGroup extends StatefulWidget {
  const UaGroup({super.key});

  @override
  State<UaGroup> createState() => _UaGroupState();
}

class _UaGroupState extends State<UaGroup> {
  /// agentCode 覆盖输入（空 = 用预设）。
  late final TextEditingController _agentCode =
      TextEditingController(text: AppSettings.instance.agentCodeOverride);

  /// 设备 id 输入（32 hex）；默认是首次启动自动生成并复用的值。
  late final TextEditingController _uniqueId =
      TextEditingController(text: AppSettings.instance.uniqueId);

  @override
  void dispose() {
    _agentCode.dispose();
    _uniqueId.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (BuildContext context, Widget? child) {
        final AppSettings s = AppSettings.instance;
        final String ua = s.resolveUserAgent();
        final UaFields? fields = UaAlgorithm.parse(ua);
        final bool needSign = UaAlgorithm.signatureRequired(ua);
        final UaKind kind = s.uaMode.kind;
        final List<UaPreset> presets = UaPresets.ofKind(kind);
        final UaPreset current = UaPresets.ofKind(kind).firstWhere(
          (UaPreset p) => p.id == s.uaPresetId,
          orElse: () => UaPresets.byId(UaPresets.defaultIdFor(kind)),
        );

        return SectionCard(
          icon: Icons.fingerprint,
          title: '服务端把你当成哪种客户端',
          subtitle: '只有两端：手机端 / PC 端。首次启动按平台选了一次'
              '（桌面 → PC 端，手机 → 手机端），之后由你手动切。',
          children: <Widget>[
            SegmentedButton<UaMode>(
              showSelectedIcon: false,
              segments: <ButtonSegment<UaMode>>[
                for (final UaMode m in UaMode.values)
                  ButtonSegment<UaMode>(
                    value: m,
                    icon: Icon(
                      m == UaMode.pc ? Icons.desktop_windows : Icons.smartphone,
                      size: 16,
                    ),
                    label: Text(m.label),
                  ),
              ],
              selected: <UaMode>{s.uaMode},
              onSelectionChanged: (Set<UaMode> v) => s.setUaMode(v.first),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: current.id,
              isExpanded: true,
              // 默认 48 的 itemHeight 会把「标题 + 副标题」两行挤爆（RenderFlex overflow），
              // 这里用单行文本 + 下方单独一行说明。
              itemHeight: null,
              decoration: const InputDecoration(labelText: '预设'),
              items: <DropdownMenuItem<String>>[
                for (final UaPreset p in presets)
                  DropdownMenuItem<String>(
                    value: p.id,
                    child: Text(
                      p.label,
                      style: const TextStyle(fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (String? id) {
                if (id != null) s.setUaPreset(id);
              },
            ),
            const SizedBox(height: 4),
            Text(
              current.detail,
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (kind == UaKind.mobile) ...<Widget>[
              const SizedBox(height: 8),
              TextField(
                controller: _agentCode,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'agentCode（留空 = 用预设）',
                  helperText: '7.0.6 / 7.0.7 = 343；7.0.2 = 264。可自行试（如 999）：'
                      '≥340 会要求 native 签名（本宿主已支持，需先用 SSO 换到 cid/sc）。',
                  helperMaxLines: 3,
                  suffixIcon: TextButton(
                    onPressed: () async {
                      await s.setAgentCodeOverride(_agentCode.text);
                      if (context.mounted) {
                        settingsToast(
                          context,
                          '已应用 agentCode：'
                          '${_agentCode.text.trim().isEmpty ? "跟随预设" : _agentCode.text.trim()}',
                        );
                      }
                    },
                    child: const Text('应用'),
                  ),
                ),
                onSubmitted: (String v) => s.setAgentCodeOverride(v),
              ),
            ],
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // Wrap 而不是 Row：两个胶囊在窄屏（360）放不下一行，Row 会 overflow
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: <Widget>[
                      StatusChip(
                        text: s.uaMode.label,
                        icon: kind == UaKind.pc
                            ? Icons.desktop_windows
                            : Icons.smartphone,
                      ),
                      StatusChip(
                        text: needSign ? 'agentCode ≥ 340 → 需签名' : 'agentCode < 340 → 走表单',
                        color: needSign
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    ua,
                    style: const TextStyle(
                      fontSize: 10.5,
                      height: 1.45,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            _notice(context, s),
            const SizedBox(height: 10),
            _versionBlock(context, s),
            if (fields != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '解析：tag=${fields.tag} · ver=${fields.versionName} · code=${fields.versionCode} · '
                  'agent=${fields.agentCode} · channel=${fields.channel}',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            const SizedBox(height: 6),
            TextField(
              controller: _uniqueId,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F]')),
                LengthLimitingTextInputFormatter(32),
              ],
              decoration: const InputDecoration(
                labelText: '设备 id（uniqueId，32 位 hex）',
                helperText: '首次启动自动生成并复用；UA 的 schild 后缀、SSO 的 device_id 都用它',
                counterText: '',
                isDense: true,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '⚠ 修改设备 id 会被服务端当成「新设备」，可能触发短信验证/风控，'
              '甚至让已登录账号被要求重新验证。默认值不要动；'
              '只有需要复用一个已受信任的设备 id 时才改。',
              style: TextStyle(
                fontSize: 11,
                height: 1.45,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
            Wrap(
              spacing: 4,
              children: <Widget>[
                TextButton.icon(
                  icon: const Icon(Icons.save_outlined, size: 16),
                  label: const Text('应用设备 id'),
                  onPressed: _applyUniqueId,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.autorenew, size: 16),
                  label: const Text('自动生成'),
                  onPressed: _regenerateUniqueId,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('复制 UA'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: ua));
                    if (context.mounted) settingsToast(context, 'UA 已复制');
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _applyUniqueId() async {
    final AppSettings s = AppSettings.instance;
    final String value = _uniqueId.text.trim().toLowerCase();
    if (!AppSettings.isValidUniqueId(value)) {
      settingsToast(context, '设备 id 必须是 32 位 hex（0-9a-f）');
      return;
    }
    if (value == s.uniqueId) {
      settingsToast(context, '设备 id 没有变化');
      return;
    }
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('修改设备 id？'),
        content: Text(
          '服务端按设备 id 识别「新设备」。修改后，账号可能被要求短信验证/风控。\n\n'
          '旧值：${s.uniqueId}\n新值：$value',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('仍然修改'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final bool written = await s.setUniqueId(value);
    if (!mounted) return;
    if (!written) {
      settingsToast(context, '写入失败：设备 id 格式不对');
      return;
    }
    _uniqueId.text = s.uniqueId;
    settingsToast(context, '已更新设备 id（UA 随之变化）');
  }

  Future<void> _regenerateUniqueId() async {
    final AppSettings s = AppSettings.instance;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('自动生成新的设备 id？'),
        content: const Text(
          '新 id 会被服务端当成「新设备」，可能触发短信验证/风控。\n'
          '平时不需要点这个；默认值会自动复用。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('生成'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.regenerateUniqueId();
    if (!mounted) return;
    _uniqueId.text = s.uniqueId;
    settingsToast(context, '已生成新的 uniqueId（UA 随之变化）');
  }

  /// 切档生效时机 + 端别代价的说明（这是本项目最容易踩的坑，写在设置页里）。
  Widget _notice(BuildContext context, AppSettings s) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool mobile = s.uaMode == UaMode.mobile;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '切档在「下一个打开的页面」生效',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: cs.primary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '学习通把网页分成 PC 端（旧版 mooc1 / 新版 mooc2-ans）和移动端网页，'
            '三套链接互不通用 —— 只换 UA 不换链接会拿到错端的页面。'
            '所以 app 里每个入口都记着两套链接，打开时按当前档位一起取：'
            '${mobile ? '手机端 UA + 移动端链接' : 'PC UA + PC 链接'}。'
            '正在看的页面不会中途被换 UA；改完档位重新进入该页面即可。',
            style: TextStyle(fontSize: 11, height: 1.5, color: cs.onSurfaceVariant),
          ),
          if (mobile) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '注意：移动端只有「任务面板」等少数入口有独立页面，'
              '作业/考试/资料等目前沿用 PC 链（UA 仍是手机档）。',
              style: TextStyle(fontSize: 11, height: 1.5, color: cs.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  /// 版本探测块：线上最新 PC / APK 版本 + 自动跟随开关。
  ///
  /// 数据来源：
  ///   PC  `k.chaoxing.com/apis/study/checkVersionInfo`（服务端按 UA 反解我方版本）
  ///   APK `apps.chaoxing.com/apis/apk/apkInfos.jspx?apkid=com.chaoxing.mobile`
  Widget _versionBlock(BuildContext context, AppSettings s) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final UaVersionInfo info = s.versionInfo;
    final bool busy = s.refreshingVersions;
    final String pcVer = s.pcVersionForUa;
    final String apkVer = s.apkVersionForUa;
    final bool pcFromNet = info.pcVersion != null;
    final bool apkFromNet = info.apkVersion != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.system_update_alt, size: 16, color: cs.primary),
              const SizedBox(width: 6),
              const Expanded(
                child: Text('版本跟随（UA 自动更新）',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
              if (busy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '立即检测',
                  icon: const Icon(Icons.refresh, size: 18),
                  onPressed: () async {
                    await s.refreshVersions(force: true);
                    if (context.mounted) {
                      settingsToast(context, s.versionInfo.hasAny
                          ? '已更新：${s.versionInfo.summary}'
                          : '检测失败：${s.versionInfo.error ?? '未知原因'}');
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              StatusChip(
                text: 'PC $pcVer${pcFromNet ? '' : '（兜底）'}',
                icon: Icons.desktop_windows,
                color: pcFromNet ? cs.primary : cs.onSurfaceVariant,
              ),
              StatusChip(
                text: 'APK $apkVer${apkFromNet ? '' : '（兜底）'}',
                icon: Icons.android,
                color: apkFromNet ? cs.primary : cs.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            info.checkedAt > 0
                ? '上次检测：${info.checkedAtLabel}'
                  '${info.error == null ? '' : '（${info.error}）'}'
                : '还没检测过（启动时自动检测一次，一天一次）',
            style: TextStyle(fontSize: 10.5, height: 1.4, color: cs.onSurfaceVariant),
          ),
          // 这里不能用 SwitchListTile：外层是带背景色的 Container（= DecoratedBox），
          // ListTile 的 inksplash/背景会被遮住，Flutter 会报 "background color may be invisible"
          // 会触发 Flutter 的 "background color may be invisible" 断言；这里用 Row + Switch。
          Row(
            children: <Widget>[
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('启动时自动检测最新版本', style: TextStyle(fontSize: 12.5)),
                    SizedBox(height: 2),
                    Text(
                      '只改 UA 里的版本号，让服务端当成最新客户端；app 安装包本身不升级',
                      style: TextStyle(fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: s.autoVersionCheck,
                onChanged: s.setAutoVersionCheck,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
