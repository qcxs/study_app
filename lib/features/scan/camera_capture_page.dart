import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:study_app/app/open_page.dart';
import 'package:study_app/features/scan/qr_decode.dart';

/// 应用内相机页（Windows 专用）。
///
/// Windows 没有 `mobile_scanner` 后端，而 `camera_windows` 又不支持取流，
/// 所以这里是「预览 + 抓拍」：
///   * [CameraPageMode.scan]：抓拍一张 → 纯 Dart 解码二维码 → 返回识别文本；
///   * [CameraPageMode.photo]：抓拍一张 → 直接返回本地图片路径（走签到上传）。
class CameraCapturePage extends StatefulWidget {
  const CameraCapturePage({
    super.key,
    this.mode = CameraPageMode.scan,
    this.preferFrontCamera = false,
    this.title = '',
    this.hint = '',
    this.allowManualUrl = false,
  });

  final CameraPageMode mode;

  /// 人脸签到要前置摄像头；普通扫码/拍照用后置（笔记本通常只有一个，取第一个）。
  final bool preferFrontCamera;
  final String title;
  final String hint;

  /// 扫码页右上角是否给一个「输入网址」按钮（截图里/没相机时也能进网页）。
  final bool allowManualUrl;

  @override
  State<CameraCapturePage> createState() => _CameraCapturePageState();
}

class _CameraCapturePageState extends State<CameraCapturePage> {
  CameraController? _controller;
  String? _error;
  bool _busy = false;

  bool get _isScan => widget.mode == CameraPageMode.scan;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final List<CameraDescription> cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('cameraNotFound', '没有找到可用的摄像头');
      }
      final CameraController controller = CameraController(
        _pickCamera(cameras),
        ResolutionPreset.high,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _busy = false;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '${e.description ?? e.code}（${e.code}）';
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  CameraDescription _pickCamera(List<CameraDescription> cameras) {
    final CameraLensDirection wanted = widget.preferFrontCamera
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    for (final CameraDescription c in cameras) {
      if (c.lensDirection == wanted) return c;
    }
    return cameras.first;
  }

  Future<void> _capture() async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    try {
      final XFile shot = await controller.takePicture();
      if (!mounted) return;
      if (!_isScan) {
        Navigator.of(context).pop(shot.path);
        return;
      }
      final Uint8List bytes = await shot.readAsBytes();
      // 解码放 isolate，避免大图卡住预览。
      final String? text = await compute(decodeQrFromImageBytes, bytes);
      if (!mounted) return;
      final String value = (text ?? '').trim();
      if (value.isEmpty) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('没识别到二维码：让二维码充满取景框、保持清晰后重试')),
        );
        return;
      }
      Navigator.of(context).pop(value);
    } on CameraException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('拍照失败：${e.description ?? e.code}')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String title = widget.title.isNotEmpty
        ? widget.title
        : (_isScan ? '扫码' : '拍照');
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: <Widget>[
          if (widget.allowManualUrl)
            IconButton(
              tooltip: '输入网址',
              icon: const Icon(Icons.keyboard),
              onPressed: () => openManualUrlPage(context),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.videocam_off_outlined, size: 40),
              const SizedBox(height: 12),
              Text(
                '摄像头不可用：$_error',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(onPressed: _open, child: const Text('重试')),
            ],
          ),
        ),
      );
    }

    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final String hint = widget.hint.trim().isNotEmpty
        ? widget.hint
        : (_isScan
            ? '对准二维码 → 点「识别」，抓拍一张后离线解码'
            : '对准要拍的内容 → 点「拍照」');
    return Column(
      children: <Widget>[
        Expanded(
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: <Widget>[
              Center(child: CameraPreview(controller)),
              Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: FilledButton.icon(
              onPressed: _busy ? null : _capture,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(_isScan ? Icons.qr_code_scanner : Icons.photo_camera),
              label: Text(_isScan ? '识别' : '拍照'),
            ),
          ),
        ),
      ],
    );
  }
}

enum CameraPageMode { scan, photo }
