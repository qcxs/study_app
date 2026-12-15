import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/sign/sign_photo.dart';

/// 拍照签到的上传签名 / 图片尺寸 / photoResult 组装。
/// 向量全部是合成值（9 开头号段），不包含真实照片或账号。
void main() {
  group('pan-yz 签名', () {
    test('md5Hex 基本向量', () {
      expect(SignPhoto.md5Hex('abc'), '900150983cd24fb0d6963f7d28e17f72');
    });

    test('按 key 排序拼 key#value# 再拼 secret', () {
      final Map<String, String> params = <String, String>{
        '_from': 'mobilelearn',
        'timestamp': '1797000000000',
        'appid': SignPhoto.appid,
        'nonce': '900123',
      };
      expect(SignPhoto.panSignature(params), 'AEA47B60F1E984175E26D48D9502C4E8');
    });

    test('signedUploadUrl 带上 signature 且可复算', () {
      final Uri url = SignPhoto.signedUploadUrl(
        timestampMs: 1797000000000,
        nonce: 900123,
      );
      expect(url.host, 'pan-yz.chaoxing.com');
      expect(url.path, '/upload/v2');
      final Map<String, String> q = url.queryParameters;
      expect(q['_from'], 'mobilelearn');
      expect(q['appid'], SignPhoto.appid);
      final String sig = q['signature']!;
      expect(sig, 'AEA47B60F1E984175E26D48D9502C4E8');
    });
  });

  group('imageSize', () {
    test('PNG IHDR', () {
      final Uint8List b = Uint8List(24);
      b.setAll(0, <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      b[16] = 0x00;
      b[17] = 0x00;
      b[18] = 0x03;
      b[19] = 0x84; // 900
      b[20] = 0x00;
      b[21] = 0x00;
      b[22] = 0x06;
      b[23] = 0x40; // 1600
      expect(SignPhoto.imageSize(b), (width: 900, height: 1600));
    });

    test('JPEG SOF0', () {
      final Uint8List b = Uint8List(24);
      b.setAll(0, <int>[0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08]);
      b[7] = 0x06;
      b[8] = 0x40; // height 1600
      b[9] = 0x03;
      b[10] = 0x84; // width 900
      expect(SignPhoto.imageSize(b), (width: 900, height: 1600));
    });

    test('认不出的格式返回 0×0', () {
      expect(SignPhoto.imageSize(Uint8List.fromList(<int>[1, 2, 3])),
          (width: 0, height: 0));
    });
  });

  group('buildPhotoResult', () {
    const String objectId = '90000000000000000000000000000002';
    const String cid = '90000000000000000000000000000001';
    const String sc = '900sfsecret';

    test('files 是 JSON 串，signConfig 的 token 按公式可复算', () {
      final Map<String, Object?> photo = SignPhoto.buildPhotoResult(
        objectId: objectId,
        resid: 9000000000000001,
        size: 123456,
        name: 'photo.jpg',
        width: 900,
        height: 1600,
        cid: cid,
        sc: sc,
        cxtimeMs: 1797000000000,
      );
      expect(photo['camera'], 5);
      expect(photo['result'], 1);
      final List<dynamic> files = jsonDecode(photo['files']! as String) as List<dynamic>;
      expect(files, hasLength(1));
      final Map<String, dynamic> f = files.single as Map<String, dynamic>;
      expect(f['objectid'], objectId);
      expect(f['resid'], '9000000000000001');
      expect(f['imageUrl'],
          'https://p.cldisk.com/star4/$objectId/origin.jpg');

      final Map<String, dynamic> conf =
          photo['signConfig']! as Map<String, dynamic>;
      expect(conf['data'], objectId);
      expect(conf['cxcid'], cid);
      expect(conf['cxtime'], '1797000000000');
      final String expected = md5
          .convert(utf8.encode('cxcid$cid' 'cxtime1797000000000' 'data$objectId' '$sc'))
          .toString();
      expect(conf['signToken'], expected);
    });
  });
}
