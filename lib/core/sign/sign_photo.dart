import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 签到照片：上传到 pan-yz 并拼出页面要的 `photoResult`。
///
/// 协议来自 7.0.6 反编译与接口样本：
///
/// ```text
/// 1) 上传：POST https://pan-yz.chaoxing.com/upload/v2
///    query: _from=mobilelearn & timestamp & appid & nonce & signature
///    signature = md5(按 key 排序拼 "key#value#" + secret).toUpperCase()
///    multipart: file（图片）+ puid
/// 2) photoResult.signConfig:
///    data      = objectId
///    cxtime    = 当前毫秒
///    cxcid     = SSO cid
///    signToken = md5("cxcid"+cid + "cxtime"+ms + "data"+objectId + sc)
/// ```
class SignPhoto {
  SignPhoto._();

  static const String appid = 'B44F2B1D-03D0-47FF-A458-B734A9BF1FD2';
  static const String secret = 'E39AB4163EC677E5BF3F80199945B1B4';

  static String md5Hex(Object data) =>
      md5.convert(data is String ? utf8.encode(data) : data as List<int>).toString();

  /// pan-yz 的签名串：`key#value#`（按 key 字典序）再拼 secret。
  static String panSignature(Map<String, String> params) {
    final List<String> keys = params.keys.toList()..sort();
    final StringBuffer sb = StringBuffer();
    for (final String k in keys) {
      sb
        ..write(k)
        ..write('#')
        ..write(params[k] ?? '')
        ..write('#');
    }
    sb.write(secret);
    return md5Hex(sb.toString()).toUpperCase();
  }

  /// 带签名的上传 URL（测试可直接校验）。
  static Uri signedUploadUrl({
    Map<String, String> base = const <String, String>{'_from': 'mobilelearn'},
    required int timestampMs,
    required int nonce,
  }) {
    final Map<String, String> params = <String, String>{
      ...base,
      'appid': appid,
      'nonce': '$nonce',
      'timestamp': '$timestampMs',
    };
    final Map<String, String> signed = <String, String>{
      ...params,
      'signature': panSignature(params),
    };
    return Uri.https('pan-yz.chaoxing.com', '/upload/v2', signed);
  }

  /// 从 JPEG / PNG 头里取宽高；读不出就返回 0×0（服务端只用来展示）。
  static ({int width, int height}) imageSize(Uint8List b) {
    if (b.length >= 24 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
      int be32(int o) =>
          (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
      return (width: be32(16), height: be32(20));
    }
    if (b.length >= 4 && b[0] == 0xFF && b[1] == 0xD8) {
      int i = 2;
      while (i + 9 < b.length) {
        if (b[i] != 0xFF) {
          i++;
          continue;
        }
        final int m = b[i + 1];
        if (m == 0xD8 || m == 0x01) {
          i += 2;
          continue;
        }
        if (m == 0xD9 || m == 0xDA) break;
        final int len = (b[i + 2] << 8) | b[i + 3];
        if (len < 2) break;
        final bool sof = (m >= 0xC0 && m <= 0xC3) ||
            (m >= 0xC5 && m <= 0xC7) ||
            (m >= 0xC9 && m <= 0xCB) ||
            (m >= 0xCD && m <= 0xCF);
        if (sof && i + 9 <= b.length) {
          final int h = (b[i + 5] << 8) | b[i + 6];
          final int w = (b[i + 7] << 8) | b[i + 8];
          return (width: w, height: h);
        }
        i += 2 + len;
      }
    }
    return (width: 0, height: 0);
  }

  static String typeOf(String filename) {
    final String lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return 'png';
    if (lower.endsWith('.webp')) return 'webp';
    return 'jpg';
  }

  static String mimeOf(String type) {
    switch (type) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  /// 上传一张图片，返回 pan-yz 的 JSON（含 `objectId` / `resid` / `data`）。
  static Future<Map<String, dynamic>> upload({
    required Uint8List bytes,
    required String filename,
    required String uid,
    required String cookie,
    required String userAgent,
    bool fromMobilelearn = true,
  }) async {
    final Uri url = signedUploadUrl(
      base: fromMobilelearn
          ? const <String, String>{'_from': 'mobilelearn'}
          : const <String, String>{},
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      nonce: Random().nextInt(1 << 30),
    );
    final String type = typeOf(filename);
    final String boundary =
        '----StudyApp${DateTime.now().microsecondsSinceEpoch}';

    final BytesBuilder body = BytesBuilder(copy: false)
      ..add(utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="$filename"\r\n'
        'Content-Type: ${mimeOf(type)}\r\n'
        '\r\n',
      ))
      ..add(bytes)
      ..add(utf8.encode(
        '\r\n--$boundary\r\n'
        'Content-Disposition: form-data; name="puid"\r\n'
        '\r\n'
        '$uid\r\n'
        '--$boundary--\r\n',
      ));
    final Uint8List payload = body.takeBytes();

    final HttpClient client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final HttpClientRequest req = await client.postUrl(url);
      req.headers.set(HttpHeaders.contentTypeHeader, 'multipart/form-data; boundary=$boundary');
      req.headers.set(HttpHeaders.contentLengthHeader, '${payload.length}');
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'zh_CN');
      // cookie 里混进非 ASCII 会让 HttpHeaders 抛 FormatException（见 CxHttp 的同名处理）
      final String safeCookie = cookie.replaceAll(RegExp(r'[^\x20-\x7E]'), '');
      if (safeCookie.isNotEmpty) req.headers.set(HttpHeaders.cookieHeader, safeCookie);
      req.add(payload);

      final HttpClientResponse resp = await req.close().timeout(const Duration(seconds: 40));
      final String text = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != HttpStatus.ok) {
        throw StateError('上传失败 HTTP ${resp.statusCode}: ${text.isEmpty ? '' : text}');
      }
      final Object? json = jsonDecode(text);
      if (json is! Map) throw StateError('上传返回不是 JSON');
      return Map<String, dynamic>.from(json);
    } finally {
      client.close(force: true);
    }
  }

  /// 页面 `CLIENT_CHOOSE_IMAGE_RESULT` 需要的那一整串对象。
  static Map<String, Object?> buildPhotoResult({
    required String objectId,
    required int resid,
    required int size,
    required String name,
    required int width,
    required int height,
    required String cid,
    required String sc,
    int? cxtimeMs,
  }) {
    final int t = cxtimeMs ?? DateTime.now().millisecondsSinceEpoch;
    final String signToken = md5Hex(
      'cxcid$cid' 'cxtime$t' 'data$objectId' '$sc',
    );
    final String type = typeOf(name);
    return <String, Object?>{
      'camera': 5,
      'files': jsonEncode(<Map<String, Object?>>[
        <String, Object?>{
          'name': name,
          'objectid': objectId,
          'width': width,
          'height': height,
          'resid': '$resid',
          'type': type,
          'size': size,
          'isMirror': 0,
          'imageUrl': 'https://p.cldisk.com/star4/$objectId/origin.jpg',
        },
      ]),
      'result': 1,
      'signConfig': <String, Object?>{
        'signToken': signToken,
        'data': objectId,
        'cxcid': cid,
        'cxtime': '$t',
      },
    };
  }
}
