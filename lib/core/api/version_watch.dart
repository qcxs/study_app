library;

// 学习通「最新版本」探测（PC 与 APK 两条渠道，均无需登录）。
//
// 端点与字段：
//   PC  k.chaoxing.com/apis/study/checkVersionInfo        → data.onLineVersionInfo.version
//   APK apps.chaoxing.com/apis/apk/apkInfos.jspx          → msg.apkInfo.showedversion
//
// PC 接口会用 UA 里的版本号判断"我方是哪个版本"，所以请求时要带一条合法 PC UA
// （见 PcUaRequest / AppSettings.buildPcRequestUa），否则回
// {"result":0,"errorMsg":"请求异常，请使用PC学习通"}。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 注入式 HTTP GET：默认走 [VersionWatch.defaultHttpGet]，测试里换成假实现。
typedef HttpTextGet = Future<String?> Function(
  Uri uri, {
  Map<String, String>? headers,
});

/// 一次探测的结果快照（可序列化，落在 [AppSettings] 里）。
class UaVersionInfo {
  const UaVersionInfo({
    this.pcVersion,
    this.apkVersion,
    this.pcDownloadUrl,
    this.apkDownloadUrl,
    this.checkedAt = 0,
    this.error,
  });

  /// 线上最新 PC 版本（如 `1.4.6`）。
  final String? pcVersion;

  /// 线上最新 APK 版本（如 `7.0.6`）。
  final String? apkVersion;

  final String? pcDownloadUrl;
  final String? apkDownloadUrl;

  /// 上次探测时间（epoch ms，0 表示从未探测）。
  final int checkedAt;

  /// 探测失败原因（成功则 null；部分成功时也可能有值）。
  final String? error;

  static const UaVersionInfo empty = UaVersionInfo();

  bool get hasAny => pcVersion != null || apkVersion != null;

  /// 展示用一句话。
  String get summary {
    if (!hasAny) {
      return error == null ? '未检测过' : '检测失败：$error';
    }
    final String pc = pcVersion ?? '?';
    final String apk = apkVersion ?? '?';
    return 'PC $pc · APK $apk';
  }

  /// 上次检测的本地时间（`yyyy-MM-dd HH:mm`），没检测过返回空串。
  String get checkedAtLabel {
    if (checkedAt <= 0) return '';
    final DateTime t = DateTime.fromMillisecondsSinceEpoch(checkedAt);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'pcVersion': pcVersion,
        'apkVersion': apkVersion,
        'pcDownloadUrl': pcDownloadUrl,
        'apkDownloadUrl': apkDownloadUrl,
        'checkedAt': checkedAt,
        'error': error,
      };

  factory UaVersionInfo.fromJson(Map<String, Object?> json) => UaVersionInfo(
        pcVersion: _s(json['pcVersion']),
        apkVersion: _s(json['apkVersion']),
        pcDownloadUrl: _s(json['pcDownloadUrl']),
        apkDownloadUrl: _s(json['apkDownloadUrl']),
        checkedAt: json['checkedAt'] is int ? json['checkedAt']! as int : 0,
        error: _s(json['error']),
      );

  static String? _s(Object? v) {
    if (v is! String) return null;
    final String t = v.trim();
    return t.isEmpty ? null : t;
  }

  String encode() => jsonEncode(toJson());

  /// 解析失败返回 [empty]（不抛，交给 UI 显示"未检测过"）。
  static UaVersionInfo decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return empty;
    try {
      final Object? obj = jsonDecode(raw);
      if (obj is Map<String, Object?>) return UaVersionInfo.fromJson(obj);
      if (obj is Map) return UaVersionInfo.fromJson(obj.cast<String, Object?>());
    } catch (_) {
      // 脏数据当没存过
    }
    return empty;
  }

  @override
  String toString() => 'UaVersionInfo($summary, checkedAt=$checkedAt, error=$error)';
}

/// PC 接口请求时要带的 UA 参数。
class PcUaRequest {
  const PcUaRequest({this.version = '1.4.6', this.devId});

  final String version;
  final String? devId;
}

/// 版本探测。
class VersionWatch {
  VersionWatch._();

  static const String pcEndpoint = 'https://k.chaoxing.com/apis/study/checkVersionInfo';
  static const String apkEndpoint = 'https://apps.chaoxing.com/apis/apk/apkInfos.jspx';

  /// APK 渠道的 apkid（市场版）。
  static const String apkId = 'com.chaoxing.mobile';

  /// 没有探测结果时用的兜底版本。
  static const String fallbackPcVersion = '1.4.6';
  static const String fallbackApkVersion = '7.0.6';

  /// 探测结果超过这个时长就去刷新（**一天一次**）。
  static const Duration staleAfter = Duration(hours: 24);

  /// PC 检查更新 URL（参数与官方一致；`skipVersion` 留空即可）。
  static Uri pcUri({String appMode = 'cxstudy', String? machineId}) => Uri.parse(
        '$pcEndpoint?skipVersion=&autoUpdate=0&autoUpdateStatus=0'
        '&afterUpdateVersion=&onMeeting=0&appMode=$appMode'
        '${machineId == null || machineId.isEmpty ? '' : '&pcMachineId=$machineId'}',
      );

  /// APK 信息 URL。
  static Uri apkUri() => Uri.parse('$apkEndpoint?apkid=$apkId');

  /// 默认实现：`dart:io` 的 HttpClient（Windows/Android 都可用），超时 15s。
  static Future<String?> defaultHttpGet(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest req = await client.getUrl(uri);
      headers?.forEach(req.headers.set);
      final HttpClientResponse res =
          await req.close().timeout(const Duration(seconds: 15));
      final String body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      return body;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 两条渠道各打一次，任一失败不影响另一条。
  ///
  /// [pcUa] 是请求 PC 接口时上报的 UA；给 null 时用 `PcUaAlgorithm` 现算一条
  /// （延迟初始化在 `AppSettings` 里，避免 core 互相依赖）。
  static Future<UaVersionInfo> check({
    HttpTextGet? httpGet,
    required String pcUa,
    String? appMode,
    String? machineId,
    int nowMs = 0,
  }) async {
    final HttpTextGet get = httpGet ?? defaultHttpGet;
    final int stamp = nowMs > 0 ? nowMs : DateTime.now().millisecondsSinceEpoch;
    String? pcVersion;
    String? apkVersion;
    String? pcUrl;
    String? apkUrl;
    final List<String> errors = <String>[];

    // ---- PC ----
    try {
      final String? body = await get(
        pcUri(appMode: appMode ?? 'cxstudy', machineId: machineId),
        headers: <String, String>{'User-Agent': pcUa},
      );
      final Map<String, Object?>? json = _asJsonMap(body);
      final Object? data = json?['data'];
      if (data is Map) {
        final Object? online = data['onLineVersionInfo'];
        if (online is Map) {
          pcVersion = UaVersionInfo._s(online['version']);
          pcUrl = UaVersionInfo._s(online['downloadurl']);
        }
      }
      if (pcVersion == null) {
        errors.add('PC：${_errOf(json) ?? '响应无法解析'}');
      }
    } catch (e) {
      errors.add('PC：$e');
    }

    // ---- APK ----
    try {
      final String? body = await get(apkUri());
      final Map<String, Object?>? json = _asJsonMap(body);
      final Object? msg = json?['msg'];
      if (msg is Map) {
        final Object? info = msg['apkInfo'];
        if (info is Map) {
          apkVersion = UaVersionInfo._s(info['showedversion']) ??
              UaVersionInfo._s(info['version']);
          apkUrl = UaVersionInfo._s(info['downloadurl']);
        }
      }
      if (apkVersion == null) {
        errors.add('APK：${_errOf(json) ?? '响应无法解析'}');
      }
    } catch (e) {
      errors.add('APK：$e');
    }

    return UaVersionInfo(
      pcVersion: pcVersion,
      apkVersion: apkVersion,
      pcDownloadUrl: pcUrl,
      apkDownloadUrl: apkUrl,
      checkedAt: stamp,
      error: errors.isEmpty ? null : errors.join('；'),
    );
  }

  static Map<String, Object?>? _asJsonMap(String? body) {
    if (body == null || body.trim().isEmpty) return null;
    try {
      final Object? obj = jsonDecode(body);
      if (obj is Map<String, Object?>) return obj;
      if (obj is Map) return obj.cast<String, Object?>();
    } catch (_) {
      return null;
    }
    return null;
  }

  static String? _errOf(Map<String, Object?>? json) {
    if (json == null) return null;
    final Object? msg = json['errorMsg'] ?? json['msg'];
    return msg is String && msg.trim().isNotEmpty ? msg.trim() : null;
  }

  /// 结果是否已经过期（用于启动时判断要不要自动刷新）。
  static bool isStale(UaVersionInfo info, {int nowMs = 0}) {
    if (info.checkedAt <= 0) return true;
    final int now = nowMs > 0 ? nowMs : DateTime.now().millisecondsSinceEpoch;
    return now - info.checkedAt > staleAfter.inMilliseconds;
  }

  /// 版本号比较：`a` 大于 `b` 返回 1，等 0，小 -1。段数不足补 0。
  static int compareVersion(String a, String b) {
    if (a == b) return 0;
    final List<String> pa = a.split('.');
    final List<String> pb = b.split('.');
    final int n = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < n; i++) {
      final int va = i < pa.length ? (int.tryParse(pa[i]) ?? 0) : 0;
      final int vb = i < pb.length ? (int.tryParse(pb[i]) ?? 0) : 0;
      if (va != vb) return va > vb ? 1 : -1;
    }
    return 0;
  }
}
