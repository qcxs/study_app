import 'package:study_app/core/sign/sign_photo.dart';

/// 人脸签到：把「选择的自拍」当作人脸采集结果回给页面。
///
/// `check-face-result` 的签名字段固定为这 5 个，按 key 排序拼
/// `key+value` 再拼 `sc`，md5 小写：
///
/// ```text
/// LiveDetectionStatus1 collectStatus1 currentFaceId<objectId>
/// cxcid<cid> cxtime<ms> + sc
/// ```
///
/// 注意：这是用**照片冒充活体**（LiveDetectionStatus 固定 1）。只用于研究/自测，
/// 服务端仍会拿 `currentFaceId` 的图做 1:1 比对。
class SignFace {
  SignFace._();

  static String canonical({
    required String currentFaceId,
    required String cid,
    required int cxtimeMs,
    int liveDetectionStatus = 1,
    int collectStatus = 1,
  }) {
    final Map<String, String> fields = <String, String>{
      'LiveDetectionStatus': '$liveDetectionStatus',
      'collectStatus': '$collectStatus',
      'currentFaceId': currentFaceId,
      'cxcid': cid,
      'cxtime': '$cxtimeMs',
    };
    final List<String> keys = fields.keys.toList()..sort();
    return keys.map((String k) => k + (fields[k] ?? '')).join();
  }

  static String signToken({
    required String currentFaceId,
    required String cid,
    required String sc,
    required int cxtimeMs,
    int liveDetectionStatus = 1,
    int collectStatus = 1,
  }) {
    return SignPhoto.md5Hex(
      canonical(
            currentFaceId: currentFaceId,
            cid: cid,
            cxtimeMs: cxtimeMs,
            liveDetectionStatus: liveDetectionStatus,
            collectStatus: collectStatus,
          ) +
          sc,
    );
  }

  /// 页面 `CLIENT_FACE_RECOGNITION_BLINK` 需要的那一组字段。
  static Map<String, Object?> buildFaceResult({
    required String currentFaceId,
    required String cid,
    required String sc,
    int? cxtimeMs,
  }) {
    final int t = cxtimeMs ?? DateTime.now().millisecondsSinceEpoch;
    return <String, Object?>{
      'currentFaceId': currentFaceId,
      'LiveDetectionStatus': 1,
      'collectStatus': 1,
      'cxcid': cid,
      'cxtime': '$t',
      'signToken': signToken(
        currentFaceId: currentFaceId,
        cid: cid,
        sc: sc,
        cxtimeMs: t,
      ),
    };
  }
}
