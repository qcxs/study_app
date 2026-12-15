import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:study_app/core/net/http_cookies.dart';

/// 学习通 SSO 登录回执（`clientId`）→ 表单签名要用的 `cxcid` / `cxSecret`。
///
/// 口径来自 7.0.6 `libsecuritylib.so` 的 `CxDevice.getDeviceInfo`（IDA 0x78754）：
///
/// ```
/// deviceInfo(JSON) --RSA public_key_encrypt(key#1, 117B 分块)--> base64 --> data
/// POST https://sso.chaoxing.com/apis/login/userLogin4Uname.do?_from=passport
///   → msg.clientId（服务端私钥签的 172 字符）
/// publicDecrypt(clientId) = { "cid": …, "sc": …, "_t": <登录毫秒> }
/// ```
///
/// 两个关键约束：
/// * `cid/sc` 与**调用这次 SSO 的 cookie 会话**绑定（`_t` == `sso_t`），换会话必须重取；
/// * 加密只会用公钥，所以不需要 native 库，`BigInt.modPow` 即可。
class SsoClient {
  SsoClient._();

  static const String endpoint =
      'https://sso.chaoxing.com/apis/login/userLogin4Uname.do?_from=passport';

  /// `getDeviceInfo` 里硬编码的 key#1（RSA-1024）模数，128 字节的 base64。
  ///
  /// 同一把公钥也用来反解 `clientId`（服务端私钥签，端侧公钥验）。
  static const String keyModulusB64 =
      'u/XfDrdIQm8cUiEgusfEgsEwbKRUs5SyhyVGKqBTbtU0kWsOIRGJDp7xGi9VcqMVeh13A688GL2hWWmWj0Dx'
      'Z3wh2cuXUMMXJon4Eh6kvqCl8ONGLOHFSKp1OXfdEuxFkkXQYJV+PPY5alWjXEEpA8dk2Jgvg2wKvRVfwVNPSEk=';

  static const int _exponent = 65537;
  static const int _blockSize = 128;
  static const int _chunkSize = _blockSize - 11; // PKCS#1 v1.5 上限 117B

  static final BigInt _modulus = _bigIntFromBytes(base64Decode(keyModulusB64));

  static final Random _random = Random.secure();

  /// 组 `getDeviceInfo` 的 JSON。字段名必须与 native 一致（顺序无所谓）。
  ///
  /// `device_id` 应该等于 UA 里的 `uniqueId`：服务端会把它和 UA/请求里的
  /// `imei` 对在一起，不一致容易被判环境异常。
  static String buildDeviceInfoJson({
    required String deviceId,
    String appName = 'com.chaoxing.mobile',
    String appVer = '7.0.7',
    String model = '23049RAD8C',
    String brand = 'Xiaomi',
    String hardware = 'qcom',
    String board = 'marble',
    String osName = 'TKQ1.221114.001',
    String osVer = '13',
    String osLang = 'zh',
    String cpuAr = 'arm64-v8a',
    String resolution = '1080x2400',
    String dpi = '560',
    int? nowMs,
  }) {
    return jsonEncode(<String, Object?>{
      'platform': 'android',
      'app_name': appName,
      'app_ver': appVer,
      'mediaDrmId': '',
      'cdtype': model,
      'os_name': osName,
      'os_ver': osVer,
      'os_lang': osLang,
      'cpu_ar': cpuAr,
      'resolution': resolution,
      'brand': brand,
      'hardware': hardware,
      'board': board,
      'dpi': dpi,
      'device_id': deviceId,
      'oaid': '',
      'cdid': '',
      'time_stamp': nowMs ?? DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// `data`：JSON → RSA 公钥分块加密 → base64（与 native 逐字节同构）。
  static String encryptDeviceInfo(String json) {
    final Uint8List raw = Uint8List.fromList(utf8.encode(json));
    final BytesBuilder out = BytesBuilder(copy: false);
    for (int off = 0; off < raw.length; off += _chunkSize) {
      final int end = min(off + _chunkSize, raw.length);
      final int partLen = end - off;
      final Uint8List block = Uint8List(_blockSize);
      block[0] = 0x00;
      block[1] = 0x02;
      final int padLen = _blockSize - 3 - partLen;
      for (int i = 0; i < padLen; i++) {
        block[2 + i] = 1 + _random.nextInt(255); // 1..255，避开 0
      }
      block[2 + padLen] = 0x00;
      block.setRange(3 + padLen, _blockSize, raw, off);
      final BigInt c = _bigIntFromBytes(block).modPow(BigInt.from(_exponent), _modulus);
      out.add(_bytesOf(c, _blockSize));
    }
    return base64Encode(out.takeBytes());
  }

  /// 反解服务端下发的 `clientId`（公钥反解 + PKCS#1 v1.5 去填充）。
  ///
  /// 失败返回 null（填充不对 / 不是 JSON / 缺字段），不抛异常。
  static SsoCredential? parseClientId(String clientId) {
    try {
      final List<int> cipher = base64Decode(_normalizeBase64(clientId));
      if (cipher.isEmpty || cipher.length % _blockSize != 0) return null;
      final BytesBuilder plain = BytesBuilder(copy: false);
      for (int off = 0; off < cipher.length; off += _blockSize) {
        final BigInt m = _bigIntFromBytes(
          Uint8List.fromList(cipher.sublist(off, off + _blockSize)),
        ).modPow(BigInt.from(_exponent), _modulus);
        final Uint8List block = _bytesOf(m, _blockSize);
        if (block[0] != 0x00 || block[1] != 0x01) return null;
        int i = 2;
        while (i < block.length && block[i] == 0xFF) {
          i++;
        }
        if (i >= block.length || block[i] != 0x00) return null;
        plain.add(block.sublist(i + 1));
      }
      final Object? obj = jsonDecode(utf8.decode(plain.takeBytes()));
      if (obj is! Map) return null;
      final String cid = '${obj['cid'] ?? ''}'.trim();
      final String sc = '${obj['sc'] ?? ''}'.trim();
      if (cid.isEmpty || sc.isEmpty) return null;
      return SsoCredential(
        cid: cid,
        sc: sc,
        issuedAtMs: int.tryParse('${obj['_t'] ?? ''}') ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// 走一次 SSO：用当前会话 cookie 换 `clientId`，再解出 `cid/sc`。
  ///
  /// 返回的 [SsoLoginResult.cookies] 是响应里的 `Set-Cookie`（`k=v` 列表），
  /// 调用方应合并回会话（SSO 可能刷新 `sso_t/sso_v` 等）。
  static Future<SsoLoginResult> login({
    required String cookie,
    required String userAgent,
    required String deviceId,
    String appVer = '7.0.7',
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (cookie.isEmpty) return const SsoLoginResult(error: '没有登录态 cookie');
    final String data = encryptDeviceInfo(
      buildDeviceInfoJson(deviceId: deviceId, appVer: appVer),
    );
    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    try {
      final HttpClientRequest req = await client.postUrl(Uri.parse(endpoint));
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/x-www-form-urlencoded');
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'zh_CN');
      req.headers.set(HttpHeaders.cookieHeader, cookie);
      req.add(utf8.encode('data=${Uri.encodeQueryComponent(data)}'));
      final HttpClientResponse res = await req.close().timeout(timeout);
      final String body =
          await res.transform(utf8.decoder).join().timeout(timeout);
      final List<String> cookies = cookiesFromResponse(res);
      if (res.statusCode != 200) {
        return SsoLoginResult(error: 'HTTP ${res.statusCode}', cookies: cookies);
      }
      final Object? json = jsonDecode(body);
      if (json is! Map) return SsoLoginResult(error: '响应不是 JSON', cookies: cookies);
      final Object? msg = json['msg'];
      if (msg is! Map) {
        return SsoLoginResult(
          error: '${json['errorMsg'] ?? json['mes'] ?? '没有 msg'}',
          cookies: cookies,
        );
      }
      final String clientId = '${msg['clientId'] ?? ''}'.trim();
      if (clientId.isEmpty) {
        return SsoLoginResult(error: '响应里没有 clientId', cookies: cookies);
      }
      final SsoCredential? cred = parseClientId(clientId);
      if (cred == null) {
        return SsoLoginResult(error: 'clientId 解不开（密钥/会话不匹配）', cookies: cookies);
      }
      return SsoLoginResult(
        credential: cred,
        cookies: cookies,
        profile: profileFromMessage(msg),
      );
    } catch (e) {
      return SsoLoginResult(error: '$e');
    } finally {
      client.close(force: true);
    }
  }

  /// 从 SSO 响应的 `msg` 里提取用户资料（**不需要额外接口**）。
  ///
  /// 响应示例字段：
  /// `userLogin4Uname.do` / `userLogin.do` 的 `msg` 同时带
  /// `puid/uid/name/nick/pic/schoolname/uname/fid/phone/unitConfigInfos`，
  /// 其中 `puid` 才是 cookie `_uid` 与头像地址用的 id（`uid` 是 personid）。
  static Map<String, Object?> profileFromMessage(Map<Object?, Object?> msg) {
    String pick(List<String> keys) {
      for (final String k in keys) {
        final Object? v = msg[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
        if (v is num) return v.toString();
      }
      return '';
    }

    final String puid = pick(<String>['puid', 'uid']);
    return <String, Object?>{
      'uid': puid,
      'personId': pick(<String>['uid']),
      'name': pick(<String>['name', 'nick']),
      'nick': pick(<String>['nick']),
      'avatar': pick(<String>['pic', 'avatar']),
      'school': pick(<String>['schoolname', 'school']),
      'uname': pick(<String>['uname']),
      'fid': pick(<String>['fid']),
      'phone': pick(<String>['phone']),
      'sex': msg['sex'],
      'isCertify': msg['isCertify'],
      'units': msg['unitConfigInfos'],
    };
  }

  static Uint8List _bytesOf(BigInt v, int len) {    final Uint8List out = Uint8List(len);
    BigInt cur = v;
    for (int i = len - 1; i >= 0; i--) {
      out[i] = (cur & BigInt.from(0xFF)).toInt();
      cur = cur >> 8;
    }
    return out;
  }

  static BigInt _bigIntFromBytes(List<int> bytes) {
    BigInt v = BigInt.zero;
    for (final int b in bytes) {
      v = (v << 8) | BigInt.from(b & 0xFF);
    }
    return v;
  }

  /// `clientId` 偶尔带 URL-safe 字符或换行，统一成标准 base64。
  static String _normalizeBase64(String raw) {
    final String s = raw.replaceAll(RegExp(r'\s'), '').replaceAll('-', '+').replaceAll('_', '/');
    return s + '=' * ((4 - s.length % 4) % 4);
  }
}

/// 解析出来的签名凭据。
class SsoCredential {
  const SsoCredential({required this.cid, required this.sc, required this.issuedAtMs});

  final String cid;
  final String sc;
  final int issuedAtMs;

  /// 设置页展示用：只露尾号。
  String get maskedCid => cid.length <= 8 ? cid : '…${cid.substring(cid.length - 8)}';
}

/// SSO 调用结果：成功时 [credential] 非空；失败时 [error] 说明原因。
class SsoLoginResult {
  const SsoLoginResult({
    this.credential,
    this.cookies = const <String>[],
    this.profile,
    this.error,
  });

  final SsoCredential? credential;
  final List<String> cookies;

  /// SSO 响应 `msg` 里的用户资料（uid=puid、name、avatar、school、uname、fid…）。
  final Map<String, Object?>? profile;

  final String? error;

  bool get ok => credential != null;
}
