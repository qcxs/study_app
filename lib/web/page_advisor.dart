import 'package:study_app/core/auth/account.dart';

/// 网页顶部智能提示（可关闭）。
class PageAdvice {
  const PageAdvice({
    required this.id,
    required this.title,
    required this.detail,
    this.actionLabel,
    this.actionUrl,
  });

  /// 规则 id（用于去重 / 记住“已关闭”）。
  final String id;
  final String title;
  final String detail;

  /// 有推荐动作时才显示按钮（例如「去 App 签到」）。
  final String? actionLabel;
  final String? actionUrl;

  String dismissalKey(String url) => '$id|$url';
}

/// 规则匹配用的上下文。
class AdviceContext {
  const AdviceContext({
    required this.url,
    required this.cookie,
    required this.flags,
    required this.uaSurface,
  });

  final String url;
  final String cookie;

  /// `cx_bridge.js#__cxPageAdvice()` 返回的布尔标记。
  final Map<String, Object?> flags;

  /// 本页**实际 UA** 的端：`pc` / `mobile`（不是设置档位）。
  final String uaSurface;

  bool flag(String key) => flags[key] == true;

  bool get isMobileUa => uaSurface == 'mobile';

  bool get looksLikeExam => url.contains('exam-ans') || url.contains('/exam/');
}

/// 一条规则：`match` 命中就由 `build` 产出提示。
///
/// **扩展方式**：
///   1. 在 `cx_bridge.js#__cxPageAdvice()` 里加一个布尔标记（只做文案识别）；
///   2. 在 `PageAdvisor.rules` 里加一条 `PageAdviceRule`（文案 + 可选动作）。
/// 删规则只删表里那一行；不需要改宿主/UI。
class PageAdviceRule {
  const PageAdviceRule({required this.match, required this.build});

  final bool Function(AdviceContext c) match;
  final PageAdvice Function(AdviceContext c) build;
}

/// 页面识别规则表。
///
/// 第一组是签到：
///   * 公众号 H5 提示“限制了参与终端” → 用 cookie 里的 `activeId/puid/courseId/
///     classId/_tid` 拼出 App 专用 `newsign/preSign`，可直接跳转。
/// 第二组是考试（只提醒，不自动切 UA）：
///   * 只允许电脑/手机端、版本过低、访问异常、要求学习通输入法。
class PageAdvisor {
  PageAdvisor._();

  static final List<PageAdviceRule> rules = <PageAdviceRule>[
    // ---------------- 签到 ----------------
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('signBlocked'),
      build: _signBlocked,
    ),
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('signLocationRequired'),
      build: _signLocationRequired,
    ),
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('signEnvError'),
      build: (_) => const PageAdvice(
        id: 'sign-env-error',
        title: '签到环境异常',
        detail: '请退出后从 App 通道重新进入签到页；不要复用旧照片。',
      ),
    ),
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('signEnded'),
      build: (_) => const PageAdvice(
        id: 'sign-ended',
        title: '签到已结束',
        detail: '已过教师设置的截止时间。',
      ),
    ),

    // ---------------- 考试（只提醒） ----------------
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('examPcOnly'),
      build: _examPcOnly,
    ),
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('examMobileOnly'),
      build: _examMobileOnly,
    ),
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('examVersionLow') && c.looksLikeExam,
      build: (_) => const PageAdvice(
        id: 'exam-version-low',
        title: '考试页提示版本过低',
        detail: '可到 设置 → UA 把版本 / agentCode 调到更高（如 7.0.7 / 343）后重新打开（仅提醒）。',
      ),
    ),
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('examAccessAbnormal') && c.looksLikeExam,
      build: (_) => const PageAdvice(
        id: 'exam-access-abnormal',
        title: '考试页提示访问异常',
        detail: '多为 cxcid/cxSecret 为空或与当前 cookie 会话不同源；请到 设置 → 账号 刷新签名凭据后重新进入（仅提醒）。',
      ),
    ),
    PageAdviceRule(
      match: (AdviceContext c) => c.flag('examInputMethod') && c.looksLikeExam,
      build: (_) => const PageAdvice(
        id: 'exam-input-method',
        title: '考试要求学习通输入法',
        detail: '桌面壳没有内置学习通输入法，可能无法进入作答；建议改用手机 App（仅提醒）。',
      ),
    ),
  ];

  /// 按顺序取第一条命中的规则。
  static PageAdvice? analyze(AdviceContext ctx) {
    for (final PageAdviceRule rule in rules) {
      try {
        if (rule.match(ctx)) return rule.build(ctx);
      } catch (_) {
        // 单条规则出错不影响其它规则
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // 签到
  // ---------------------------------------------------------------------------
  static PageAdvice _signBlocked(AdviceContext c) {
    final String? appUrl = appSignUrl(pageUrl: c.url, cookie: c.cookie);
    return PageAdvice(
      id: 'sign-terminal-blocked',
      title: '该签到限制了参与终端',
      detail: appUrl == null
          ? '当前是公众号网页入口，请改用 App 在本课程任务下签到。'
          : '当前是公众号网页入口，改用 App 通道可以直接签到。',
      actionLabel: appUrl == null ? null : '去 App 签到',
      actionUrl: appUrl,
    );
  }

  /// 位置签到：公众号页不能提供定位，推荐走 App 通道（进去后用「位置库」选点）。
  static PageAdvice _signLocationRequired(AdviceContext c) {
    final String? appUrl = appSignUrl(pageUrl: c.url, cookie: c.cookie);
    return PageAdvice(
      id: 'sign-location-required',
      title: '该签到需要位置信息',
      detail: appUrl == null
          ? '公众号网页拿不到定位，请用手机 App 扫码签到。'
          : '公众号网页拿不到定位，改用 App 通道；进去后从「位置库」选一个位置。',
      actionLabel: appUrl == null ? null : '去 App 签到',
      actionUrl: appUrl,
    );
  }

  /// 从公众号签到页 URL + 账号 cookie 拼出 App 专用签到入口。
  ///
  /// 返回 null 表示信息不全（例如 cookie 里没有课程上下文），此时只显示提示、不给按钮。
  static String? appSignUrl({required String pageUrl, required String cookie}) {
    final Uri? u = Uri.tryParse(pageUrl);
    if (u == null) return null;
    if (!u.host.contains('mobilewx.chaoxing.com')) return null;
    if (!u.path.contains('/stuSignController/preSign')) return null;

    final String activeId = (u.queryParameters['activeId'] ?? '').trim();
    final String puid = (u.queryParameters['puid'] ??
            (Account.cookieValue(cookie, '_uid') ?? ''))
        .trim();
    if (activeId.isEmpty || puid.isEmpty) return null;

    final Map<String, String> course = _courseIds(cookie);
    final String courseId = course['courseId'] ?? '';
    final String classId = course['classId'] ?? '';
    if (courseId.isEmpty || classId.isEmpty) return null;

    final String tid = Account.cookieValue(cookie, '_tid') ?? '';
    return 'https://mobilelearn.chaoxing.com/newsign/preSign'
        '?courseId=$courseId&classId=$classId&activePrimaryId=$activeId'
        '&general=1&sys=1&ls=1&appType=15&&tid=$tid&uid=$puid&ut=s';
  }

  /// 课程上下文在 cookie `_mobilewx_fromMyCourse` 里（是一整条课程页 URL）。
  static Map<String, String> _courseIds(String cookie) {
    final String raw = Account.cookieValue(cookie, '_mobilewx_fromMyCourse') ?? '';
    if (raw.isEmpty) return const <String, String>{};
    String decoded;
    try {
      decoded = Uri.decodeComponent(raw);
    } catch (_) {
      decoded = raw;
    }
    final int q = decoded.indexOf('?');
    if (q < 0) return const <String, String>{};
    final Map<String, String> out = <String, String>{};
    for (final String part in decoded.substring(q + 1).split('&')) {
      final int i = part.indexOf('=');
      if (i <= 0) continue;
      try {
        out[part.substring(0, i)] = Uri.decodeComponent(part.substring(i + 1));
      } catch (_) {
        out[part.substring(0, i)] = part.substring(i + 1);
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // 考试（只提醒切 UA / 刷新凭据，不自动动手）
  // ---------------------------------------------------------------------------
  static PageAdvice _examPcOnly(AdviceContext c) {
    return PageAdvice(
      id: 'exam-terminal-pc',
      title: '考试要求电脑端',
      detail: c.isMobileUa
          ? '当前是手机端 UA。请到 设置 → UA 切到 PC 端后重新打开本页（仅提醒，不自动切换）。'
          : '当前已是 PC 端 UA；若仍被拦，说明服务端要“电脑客户端”标记，建议改用手机端入口。',
    );
  }

  static PageAdvice _examMobileOnly(AdviceContext c) {
    return PageAdvice(
      id: 'exam-terminal-mobile',
      title: '考试要求手机端',
      detail: c.isMobileUa
          ? '当前已是手机端 UA；若仍被拦，请确认 UA 是真实 App 档（含 schild）后重新打开。'
          : '当前是 PC 端 UA。请到 设置 → UA 切到手机端后重新打开本页（仅提醒，不自动切换）。',
    );
  }
}
