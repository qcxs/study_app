import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

import 'package:study_app/features/scan/qr_decode.dart';

/// Windows 端「抓拍一张 → 纯 Dart 解码」的离线自检：
/// 自己编一张二维码再解回来，不涉及相机与真实账号（内容用 9 开头合成号段）。
void main() {
  test('二维码图片能解出原文', () {
    const String text =
        'SIGNIN:aid=9500000000000001&source=15&Code=9008&enc=90000000000000000000000000000003';
    expect(decodeQrFromImageBytes(_qrPng(text)), text);
  });

  test('没有二维码的纯色图返回 null', () {
    final img.Image blank = img.Image(width: 64, height: 64);
    img.fill(blank, color: img.ColorRgb8(255, 255, 255));
    expect(decodeQrFromImageBytes(img.encodePng(blank)), isNull);
  });

  test('不是图片的字节返回 null', () {
    expect(decodeQrFromImageBytes(Uint8List.fromList(<int>[1, 2, 3, 4])), isNull);
  });

  test('1-bit PNG（createqr 那种位深）也能解，不抛 RangeError', () {
    // 夹具：328×328 1-bit（bit depth 1）PNG，内容是下方合成文本。
    // 学习通 `/createqr` 下发的二维码就是这种位深，`getBytes` 返回打包位。
    const String text =
        'https://example.invalid/qr?uuid=90000000000000000000000000000001';
    final Uint8List png = base64Decode(_qr1BitBase64);
    expect(img.decodePng(png)!.format, img.Format.uint1);
    expect(decodeQrFromImageBytes(png), text);
  });
}

/// 用 zxing2 的编码器造一张带 4 模块静区、放大的 PNG。
Uint8List _qrPng(String text, {int scale = 8, int quiet = 4}) {  final QRCode qr = Encoder.encode(text, ErrorCorrectionLevel.l);
  final matrix = qr.matrix!;
  final int side = (matrix.width + quiet * 2) * scale;
  final img.Image image = img.Image(width: side, height: side);
  img.fill(image, color: img.ColorRgb8(255, 255, 255));
  for (int y = 0; y < matrix.height; y++) {
    for (int x = 0; x < matrix.width; x++) {
      if (matrix.get(x, y) != 1) continue;
      img.fillRect(
        image,
        x1: (x + quiet) * scale,
        y1: (y + quiet) * scale,
        x2: (x + quiet + 1) * scale - 1,
        y2: (y + quiet + 1) * scale - 1,
        color: img.ColorRgb8(0, 0, 0),
      );
    }
  }
  return img.encodePng(image);
}

/// 328×328 / bit depth 1 的二维码 PNG，内容为
/// `https://example.invalid/qr?uuid=90000000000000000000000000000001`。
/// 内联而不是现造：`image` 的 `encodePng` 不会输出 1-bit，位深得靠外部转换。
const String _qr1BitBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAUgAAAFIAQAAAAAab1qeAAABwklEQVR42u2aQY4EIQwD7dX+/8u1h4SG0V46zNWMNGoJn0rgmIDRy/GjKKOMMsoo9/iVJNc3MtL6s8SeCc8BT1FULVngBsueCc+Z0nYtUB313nsmlG6UFpIlu3d9KN3td20DNds/P5iG54BngTMS2v7pZyY8Rzx97PleocafM+H5ZvyzyVqcrqiU/T5VCuDY8vQHQqD+AYTnYH0+Vej8c+UnJ88PlTbC7qjUld0dR02t2PB8rUS2q64flulV5Qmlef7sAuRVioxFn+LDc+afu8ifef7JoY5/DnkeJ6QdmerwycIdnhMlAoRPtpbBin/e5Xl3b66OmWWjeHVFw3PGs6rPmT/dVIl/jvNnb+//+dOPq4bnQGlhqNPm4aDJn7f9OrdVSsJeB04hQ/zzm/y5M9OqRvHPudJ1U4RYtx2Go+kUSsP8uU7u+wRvGSv5864ePbse9wotmILcF1/254/uUrdDtFJoeN68D3k6nkZ6bjhT3y/fh3y8sdkT8c9x/qw25zpktpvWR/qf1+8ZqgiJHUTZlhqeV8p+cYOEwVQeDaWZcl0a+6zx6Gkph9Ld+xBWn2k37NL//Op9SChFGWWUUb4af4Kf8oqDHtRLAAAAAElFTkSuQmCC';

