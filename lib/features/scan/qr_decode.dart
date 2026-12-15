import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

/// 从一张图片（JPEG/PNG/WEBP…）里识别二维码，返回文本；识别不到返回 `null`。
///
/// 纯 Dart 实现，不依赖平台插件：Windows 的 `camera_windows` 不支持取流，
/// 所以扫码是「抓拍一张 → 在这里解码」；也可以直接拿本地图片做离线识别。
/// 耗时在几十到几百毫秒量级，UI 侧请放到 isolate（`compute`）里跑。
String? decodeQrFromImageBytes(Uint8List bytes) {
  final img.Image? decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  try {
    // 先统一成 8 位 / 4 通道：1-bit（如 `createqr` 下发的二维码 PNG）、
    // 调色板、灰度的 `getBytes` 是**打包位**，长度不是 w*h*4，
    // 直接 `buffer.asInt32List()` 会抛 RangeError（例如 270×270 的 1-bit 图）。
    final img.Image rgba =
        decoded.convert(format: img.Format.uint8, numChannels: 4);
    final Uint8List raw = rgba.getBytes(order: img.ChannelOrder.rgba);
    final LuminanceSource source = RGBLuminanceSource(
      rgba.width,
      rgba.height,
      raw.buffer.asInt32List(raw.offsetInBytes, raw.lengthInBytes ~/ 4),
    );
    final Result result = QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source)));
    return result.text;
  } catch (_) {
    // 没找到二维码 / 图太糊 / 格式不支持：统一按「没识别到」处理。
    return null;
  }
}
