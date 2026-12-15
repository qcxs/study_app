import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:study_app/core/platform/native_channel.dart';
import 'package:study_app/features/scan/camera_capture_page.dart';
import 'package:study_app/features/scan/camera_support.dart';

enum _PhotoChoice { file, camera, configured }

/// 签到拍照的“来源选择”弹窗。
///
/// 三个来源：
///   * 「选择照片」：本地文件（两端都可用）；
///   * 「拍照」：手机端调系统相机（`image_picker`，需要运行时相机权限）；
///     Windows 用应用内相机页（`camera_windows` 抓拍）；
///   * 「使用已设置的照片」：设置里预置的固定路径（仅当有配置时出现）。
///
/// 返回值：本地图片绝对路径；用户取消 / 相机不可用时返回 null。
Future<String?> pickSignPhotoInteractive({
  required BuildContext context,
  String configuredPath = '',
  String title = '上传签到照片',
  String hint = '',
  bool preferFrontCamera = false,
}) async {
  final String configured = configuredPath.trim();
  final _PhotoChoice? choice = await showDialog<_PhotoChoice>(
    context: context,
    builder: (BuildContext c) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (hint.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                hint,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(c).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('选择照片'),
            subtitle: const Text('从本地文件选择一张图片'),
            onTap: () => Navigator.pop(c, _PhotoChoice.file),
          ),
          ListTile(
            enabled: CameraSupport.supported,
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('拍照'),
            subtitle: Text(
              !CameraSupport.supported
                  ? CameraSupport.unavailableReason
                  : (CameraSupport.usesSystemCamera
                      ? '调起系统相机拍照（需要相机权限）'
                      : (CameraSupport.usesInAppCamera
                          ? '用电脑摄像头拍照'
                          : '用相机拍照')),
            ),
            onTap: CameraSupport.supported
                ? () => Navigator.pop(c, _PhotoChoice.camera)
                : null,
          ),
          if (configured.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('使用已设置的照片'),
              subtitle: Text(
                configured,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.pop(c, _PhotoChoice.configured),
            ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('取消'),
        ),
      ],
    ),
  );
  if (choice == null) return null;
  if (choice == _PhotoChoice.configured) return configured;
  if (choice == _PhotoChoice.camera) {
    if (!context.mounted) return null;
    return _captureWithCamera(
      context,
      preferFrontCamera: preferFrontCamera,
      hint: hint,
    );
  }
  final PlatformFile? result = await FilePicker.pickFile(
    type: FileType.image,
    dialogTitle: '选择签到照片',
  );
  final String? path = result?.path;
  return (path == null || path.isEmpty) ? null : path;
}

/// 拍一张照片，返回本地文件绝对路径。
Future<String?> _captureWithCamera(
  BuildContext context, {
  required bool preferFrontCamera,
  required String hint,
}) async {
  if (CameraSupport.usesSystemCamera) {
    return _captureWithSystemCamera(context, preferFrontCamera: preferFrontCamera);
  }
  if (!context.mounted) return null;
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => CameraCapturePage(
        mode: CameraPageMode.photo,
        preferFrontCamera: preferFrontCamera,
        hint: hint,
      ),
    ),
  );
}

/// 手机端：清单里声明了 `CAMERA`，所以系统相机 Intent 需要先拿到运行时授权。
Future<String?> _captureWithSystemCamera(
  BuildContext context, {
  required bool preferFrontCamera,
}) async {
  final bool granted = await NativeChannel.requestCameraPermission();
  if (!granted) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('没有相机权限：请到系统设置里允许「相机」后重试')),
      );
    }
    return null;
  }
  try {
    final XFile? shot = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice:
          preferFrontCamera ? CameraDevice.front : CameraDevice.rear,
      imageQuality: 90,
      maxWidth: 2048,
    );
    final String? path = shot?.path;
    return (path == null || path.isEmpty) ? null : path;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('拍照失败：$e')),
      );
    }
    return null;
  }
}
