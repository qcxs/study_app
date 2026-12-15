import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:study_app/app/open_page.dart';
import 'package:study_app/core/platform/scan_content.dart';
import 'package:study_app/features/scan/scan_page.dart';

/// 全局「扫一扫」入口（顶栏 / 侧栏固定按钮）。
///
/// 只负责「识别 + 给出下一步」，不绑定业务：
///   * 能解析出链接（含电脑端登录确认的 uuid+enc）→ 可直接在 App 内打开；
///   * 其它内容（例如 `SIGNIN:…` 签到二维码）→ 提示去对应页面用，同时提供复制。
///
/// 签到页自己的扫一扫仍走 `showSignScanCodeDialog`（那边要回填给页面）。
Future<void> openQuickScan(BuildContext context) async {
  final String? raw = await Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => const ScanPage(title: '扫一扫', allowManualUrl: true),
    ),
  );
  final String text = (raw ?? '').trim();
  if (text.isEmpty || !context.mounted) return;
  await _showResult(context, text);
}

enum _ScanAction { open, copy }

Future<void> _showResult(BuildContext context, String text) async {
  final ColorScheme cs = Theme.of(context).colorScheme;
  final String? url = extractUrlFromQr(text);
  final bool signIn = text.toUpperCase().startsWith('SIGNIN:');

  final _ScanAction? action = await showModalBottomSheet<_ScanAction>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '扫码结果',
              style: Theme.of(ctx)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                text,
                maxLines: 6,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
            if (signIn)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '这是签到二维码：请到签到页面里用「摄像头扫码」（这里只做识别与复制）。',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              )
            else if (url == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '没有识别出可打开的链接，可以复制后自行使用。',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                if (url != null) ...<Widget>[
                  FilledButton.icon(
                    onPressed: () => Navigator.of(ctx).pop(_ScanAction.open),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('打开链接'),
                  ),
                  const SizedBox(width: 8),
                ],
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(ctx).pop(_ScanAction.copy),
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('复制'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('关闭'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  if (action == null || !context.mounted) return;
  if (action == _ScanAction.open && url != null) {
    await openApkPage(context, title: '扫码结果', url: url);
    return;
  }
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('已复制扫码内容')),
    );
  }
}
