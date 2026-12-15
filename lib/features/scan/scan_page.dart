import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:study_app/app/open_page.dart';
import 'package:study_app/features/scan/camera_capture_page.dart';
import 'package:study_app/features/scan/camera_support.dart';

/// 扫二维码 → 返回识别到的文本。
///
/// 平台分工：
///   * Android / iOS / macOS：`mobile_scanner` 实时预览识别；
///   * Windows：`camera_windows` 预览 + 抓拍一张，再用纯 Dart 解码
///     （`CameraCapturePage`），因为 Windows 上没有实时取流后端；
///   * 其它平台：提示当前平台没有相机后端。
///
/// [allowManualUrl] 为 true 时，页面右上角多一个「输入网址」按钮（快捷扫码入口用）。
class ScanPage extends StatelessWidget {
  const ScanPage({
    super.key,
    this.title = '',
    this.hint = '',
    this.allowManualUrl = false,
  });

  final String title;
  final String hint;
  final bool allowManualUrl;

  /// 当前平台有没有可用的相机扫码后端。
  static bool get supported => CameraSupport.supported;

  @override
  Widget build(BuildContext context) {
    final String pageTitle = title.trim().isNotEmpty ? title : '扫二维码';
    if (!CameraSupport.supported) {
      return Scaffold(
        appBar: AppBar(title: Text(pageTitle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '${CameraSupport.unavailableReason}。\n请改用手动输入/粘贴。',
                  textAlign: TextAlign.center,
                ),
                if (allowManualUrl) ...<Widget>[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => openManualUrlPage(context),
                    icon: const Icon(Icons.keyboard, size: 18),
                    label: const Text('输入网址打开'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    if (CameraSupport.usesInAppCamera) {
      return CameraCapturePage(
        mode: CameraPageMode.scan,
        title: pageTitle,
        hint: hint,
        allowManualUrl: allowManualUrl,
      );
    }
    return _LiveScannerPage(
      title: pageTitle,
      hint: hint,
      allowManualUrl: allowManualUrl,
    );
  }
}

/// 手机端：`mobile_scanner` 实时扫码。
class _LiveScannerPage extends StatefulWidget {
  const _LiveScannerPage({
    required this.title,
    required this.hint,
    required this.allowManualUrl,
  });

  final String title;
  final String hint;
  final bool allowManualUrl;

  @override
  State<_LiveScannerPage> createState() => _LiveScannerPageState();
}

class _LiveScannerPageState extends State<_LiveScannerPage> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: <BarcodeFormat>[BarcodeFormat.qrCode],
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final Barcode b in capture.barcodes) {
      final String? raw = b.rawValue;
      if (raw != null && raw.isNotEmpty) {
        _handled = true;
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: <Widget>[
          if (widget.allowManualUrl)
            IconButton(
              tooltip: '输入网址',
              icon: const Icon(Icons.keyboard),
              onPressed: () => openManualUrlPage(context),
            ),
          IconButton(
            tooltip: '手电筒',
            icon: const Icon(Icons.flashlight_on),
            onPressed: () => _controller.toggleTorch(),
          ),
          IconButton(
            tooltip: '切换摄像头',
            icon: const Icon(Icons.cameraswitch),
            onPressed: () => _controller.switchCamera(),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (BuildContext context, MobileScannerException error) =>
                _ScannerError(error: error, onRetry: _controller.start),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                widget.hint.trim().isNotEmpty
                    ? widget.hint
                    : '对准二维码，保持在取景框内',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 相机打不开时（最常见是没给权限）给出可操作的提示。
class _ScannerError extends StatelessWidget {
  const _ScannerError({required this.error, required this.onRetry});

  final MobileScannerException error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final bool denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    final String detail = error.errorDetails?.message ?? error.errorCode.name;
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 40),
              const SizedBox(height: 12),
              Text(
                denied
                    ? '没有相机权限：请到系统设置里允许「相机」后重试。'
                    : '相机打不开：$detail',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(onPressed: onRetry, child: const Text('重试')),
            ],
          ),
        ),
      ),
    );
  }
}
