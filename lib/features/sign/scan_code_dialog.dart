import 'package:flutter/material.dart';
import 'package:study_app/features/scan/camera_support.dart';
import 'package:study_app/features/scan/scan_page.dart';

/// 签到页 `CLIENT_BARCODE_SCANNER`（扫一扫）的宿主侧实现。
///
/// 两个入口，结果都回到同一条返回路径：
///   * 「摄像头扫码」：手机端实时识别，Windows 端抓拍识别（`ScanPage`）；
///   * 粘贴框：二维码内容**每次都会变**（服务端每次下发的
///     `SIGNIN:aid=…&Code=…&enc=…` 都不同），不做缓存，由用户粘贴本次那一条。
///
/// 返回：二维码内容（已 trim）；用户取消返回 null。
Future<String?> showSignScanCodeDialog(
  BuildContext context, {
  String title = '扫码签到',
  String hint = '',
}) async {
  final TextEditingController controller = TextEditingController();
  final Object? result = await showDialog<Object>(
    context: context,
    builder: (BuildContext c) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              hint.trim().isNotEmpty
                  ? hint
                  : '二维码每次都会变：用「摄像头扫码」，或粘贴本次扫到的那一条。',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(c).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextField(
            controller: controller,
            autofocus: !ScanPage.supported,
            minLines: 3,
            maxLines: 5,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            decoration: const InputDecoration(
              labelText: '二维码内容',
              hintText: 'SIGNIN:aid=…&source=15&Code=…&enc=…',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            enabled: ScanPage.supported,
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.qr_code_scanner),
            title: const Text('摄像头扫码'),
            subtitle: Text(
              !ScanPage.supported
                  ? CameraSupport.unavailableReason
                  : (CameraSupport.usesInAppCamera ? '用电脑摄像头扫，抓拍一张自动识别' : '用相机扫本次二维码'),
            ),
            onTap: ScanPage.supported
                ? () => Navigator.pop(c, const _CameraScanRequest())
                : null,
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, controller.text.trim()),
          child: const Text('确定'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result is _CameraScanRequest) {
    if (!context.mounted) return null;
    final String? scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const ScanPage(title: '扫码签到'),
      ),
    );
    final String code = (scanned ?? '').trim();
    return code.isEmpty ? null : code;
  }
  final String trimmed = (result is String ? result : '').trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// 弹窗里选了「摄像头扫码」的标记（避免和用户粘贴的文本混淆）。
class _CameraScanRequest {
  const _CameraScanRequest();
}
