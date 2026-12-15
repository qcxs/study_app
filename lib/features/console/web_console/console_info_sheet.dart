import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/diag/bridge_log.dart';
import 'package:study_app/features/console/web_console/console_format.dart';
import 'package:study_app/web/web_host.dart';

/// 信息面板（原状态条 + 探针 + 自检 + 日志入口）。
///
/// 顶栏不再挂一排 chip，桥注入 / 请求数 / 探针结论 / UA 档位 / 自检结果 / 日志
/// 全部收进这个 bottom sheet。
Future<void> showConsoleInfoSheet(
  BuildContext context, {
  required BridgeLog log,
  required String currentUrl,
  required String uaTag,
  required String policyLabel,
  required bool hasSelfTest,
  required Future<void> Function() onSelfTest,
  required VoidCallback onOpenLog,
  required Future<void> Function() onCookieLogin,
  required Future<void> Function() onCaptureSession,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        minChildSize: 0.35,
        builder: (BuildContext context, ScrollController controller) {
          return AnimatedBuilder(
            animation: log,
            builder: (BuildContext context, Widget? child) {
              final List<BridgeLogEntry> entries = log.entries;
              final bool injected = entries.any(
                (BridgeLogEntry e) =>
                    e.title == 'bridge installed' ||
                    e.detail.contains('bridge installed'),
              );
              final ColorScheme cs = Theme.of(context).colorScheme;
              return ListView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        '状态',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        icon: const Icon(Icons.verified_outlined, size: 16),
                        label: const Text('桥自检'),
                        onPressed: onSelfTest,
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.article_outlined, size: 16),
                        label: Text('日志 ${entries.length}'),
                        onPressed: onOpenLog,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      StatusChip(
                        text: injected ? '桥已注入' : '桥未注入',
                        icon: injected ? Icons.check_circle : Icons.error_outline,
                        color: injected ? cs.primary : cs.error,
                      ),
                      StatusChip(text: '请求 ${log.requestCount}', color: cs.tertiary),
                      StatusChip(text: '回复 ${log.replyCount}', color: cs.tertiary),
                      StatusChip(
                        text: '未注册 ${log.unknownCount}',
                        color: log.unknownCount > 0 ? cs.error : cs.outline,
                      ),
                      StatusChip(text: uaTag, color: cs.primary),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _Kv('当前地址', currentUrl.isEmpty ? '(未加载)' : currentUrl, mono: true),
                  _Kv('UA 策略', policyLabel),
                  _Kv('宿主后端', webHostBackendName),
                  _Kv('登录态', Account.instance.describe()),
                  const Divider(height: 20),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      OutlinedButton.icon(
                        icon: const Icon(Icons.vpn_key_outlined, size: 16),
                        label: const Text('Cookie 登录'),
                        onPressed: () async {
                          Navigator.of(context).pop();
                          await onCookieLogin();
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.key, size: 16),
                        label: const Text('读取登录态'),
                        onPressed: onCaptureSession,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.checklist, size: 16),
                        label: const Text('自检结果'),
                        onPressed: () {
                          if (!hasSelfTest) {
                            onSelfTest();
                          } else {
                            Navigator.of(context).pop();
                            onOpenLog();
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('最近事件', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  if (entries.isEmpty)
                    const Text('（还没有桥事件）', style: TextStyle(fontSize: 12))
                  else
                    for (final BridgeLogEntry e in entries.take(8))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            SizedBox(
                              width: 54,
                              child: Text(
                                e.kindText,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontFamily: 'monospace',
                                  color: logKindColor(e.kind),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                '${e.title}  ${e.detail}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              );
            },
          );
        },
      );
    },
  );
}

class _Kv extends StatelessWidget {
  const _Kv(this.label, this.value, {this.mono = false});

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
