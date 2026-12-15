/// 本地开发环境模板（**默认关闭，不含任何真实凭据**）。
///
/// 可在此填入调试用 Cookie / 考试页地址，并把 [enabled] 设为 true；
/// **提交前务必改回 enabled=false 且 cookie 为空**。
class LocalEnv {
  /// 只有显式为 true 时才使用下面的真实 Cookie / 考试地址。
  static const bool enabled = false;

  /// 示例 UA（uid 全 0）。真实值由 UA 算法生成，见 `core/ua/ua_algorithm.dart`。
  static const String userAgent =
      'Dalvik/2.1.0 (Linux; U; Android 15; EXAMPLE Build/V417IR) '
      '(schild:00000000000000000000000000000000) (device:EXAMPLE) '
      'Language/zh_CN_#Hans '
      'com.chaoxing.mobile/ChaoXingStudy_3_7.0.6_android_phone_10997_264 '
      '(@Kalimdor)_00000000000000000000000000000000';

  /// 考试页地址（示例占位；真实地址带 taskrefId/enc_task 等账号相关参数）。
  static const String examUrl =
      'https://mooc1.chaoxing.com/exam-ans/exam/phone/task-exam'
      '?taskrefId=0&courseId=0&classId=0&userId=0&role=&source=0'
      '&enc_task=0&cpi=0&vx=1';

  /// 登录态（`k=v; k2=v2`）。默认空：登录请走 App 里的登录页。
  static const String cookie = '';
}