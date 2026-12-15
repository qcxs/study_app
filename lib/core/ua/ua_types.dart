import 'package:study_app/core/ua/pc_ua_algorithm.dart';
import 'package:study_app/core/ua/ua_algorithm.dart';

/// UA 的「档位」——决定这一条 UA 冒充的是哪种客户端。
enum UaKind {
  /// 手机 App 形态：服务端手机端门（`task-exam`）只认它。
  mobile,

  /// PC 形态：桌面浏览器或电脑客户端（`chaoxingExamPc_electron`）。
  pc,
}

/// 学习通网页的「端」——**同一功能在两端是两套链接**：
///   * `pc`     ：PC 端网页（`i.chaoxing.com` 门户、旧版 `mooc1.chaoxing.com`、新版 `mooc2-ans`）；
///   * `mobile` ：移动端网页（`mobilelearn.chaoxing.com` 那一套）。
///
/// UA 与链接必须一起切：拿手机 UA 打开 PC 链会被重定向/降级，拿 PC UA 打开
/// 移动链则拿不到移动布局。所以入口统一用 `CxTarget`（`core/cx_target.dart`）
/// 描述「逻辑入口 = 两套链接」，打开时按当前档位一次性决定 UA + 链接。
enum CxSurface {
  /// 移动端网页。
  mobile,

  /// PC 端网页。
  pc;

  bool get isPc => this == CxSurface.pc;

  String get label => isPc ? 'PC 端' : '手机端';
}

/// 用户可选的 UA 档位（设置里只有两选，**没有「自动」也没有「自定义」**）。
///
/// 档位在**首次启动按平台选一次**（桌面 → PC，手机/平板 → 手机端）并落盘，
/// 之后由用户显式切换。
enum UaMode {
  /// 固定用手机 App UA（可在手机档预设里换机型/版本）。
  mobile,

  /// 固定用 PC UA（浏览器 / 电脑客户端）。
  pc;

  CxSurface get surface => this == UaMode.pc ? CxSurface.pc : CxSurface.mobile;

  String get label => this == UaMode.pc ? 'PC 端' : '手机端';

  /// 与 [UaKind] 同一套语义（预设库按 kind 分组）。
  UaKind get kind => this == UaMode.pc ? UaKind.pc : UaKind.mobile;

  static UaMode ofSurface(CxSurface s) => s.isPc ? UaMode.pc : UaMode.mobile;
}

/// 页面级 UA 策略：让「登录页必须 PC」「手机考试门必须 App UA」这类硬约束
/// 有明确的默认值，同时**允许页面内再改**（改完标记为本页覆盖）。
enum UaPolicy {
  /// 跟随设置（默认）。
  follow,

  /// 默认手机 App UA（用手机档当前预设）。手机端考试门、扫码确认页用。
  mobile,

  /// 固定桌面浏览器 UA（登录页只认它，用 App UA 会被重定向到下载页）。
  pcBrowser,

  /// 默认 PC 客户端 UA（带 `chaoxingExamPc_electron`，PC 考试页用）。
  pcExam,
}

/// 一条内置 UA 预设。
///
/// 手机档的两条是**按算法现场生成**（`schild` 由 [UaAlgorithm] 算出），
/// 所以换机型/版本只要改参数；PC 档是固定字符串（官方就是这么明写的）。
class UaPreset {
  const UaPreset({
    required this.id,
    required this.label,
    required this.detail,
    required this.kind,
    this.fixed,
    this.httpAgent,
    this.model,
    this.versionName,
    this.versionCode,
    this.agentCode,
    this.pcClient = false,
  });

  final String id;
  final String label;
  final String detail;
  final UaKind kind;

  /// PC 档：直接就是最终 UA。
  final String? fixed;

  /// 手机档：算法参数。
  final String? httpAgent;
  final String? model;
  final String? versionName;
  final int? versionCode;
  final String? agentCode;

  /// PC 档：不是固定串，而是按官方 PC 客户端算法**现算**（版本可随线上最新版走）。
  final bool pcClient;

  /// 生成最终 UA。[uniqueId] 是本安装实例的 32 hex 设备 id，
  /// 由 [AppSettings] 生成并持久化。
  ///
  /// [version] 非空时覆盖预设里的版本号（自动跟随线上最新版）；PC 客户端形态用它算 `schild`。
  ///
  /// [agentCode] 非空时覆盖预设里的 agentCode（设置里可手填；不同构建的常量
  /// 不同，考试门/版本门会按它判）。
  String build(String uniqueId, {String? version, String? agentCode}) {
    final String? f = fixed;
    if (f != null) return f;
    final String ver = version ?? versionName!;
    if (pcClient) {
      return PcUaAlgorithm.buildFull(version: ver, devId: uniqueId);
    }
    return UaAlgorithm.build(
      UaProfile(
        httpAgent: httpAgent!,
        model: model!,
        versionName: ver,
        versionCode: versionCode!,
        agentCode: (agentCode == null || agentCode.isEmpty) ? this.agentCode! : agentCode,
        uniqueId: uniqueId,
      ),
    );
  }
}
