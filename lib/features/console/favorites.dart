import 'dart:convert';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/features/console/bridge_test_page.dart';

/// 一个网页收藏。
///
/// 网页页面以常驻浏览器形态呈现 ——
/// `i.chaoxing.com` 为默认页，考试/登录/扫码/课程这些只是**收藏项**，
/// 点了就在同一个 WebView 里导航。这样「一个 web 走天下」，也省掉每次重开页面的开销。
class WebFavorite {
  const WebFavorite({
    required this.id,
    required this.title,
    required this.url,
    this.icon = 'public',
    this.policy = UaPolicy.follow,
    this.fixed = false,
  });

  final String id;
  final String title;
  final String url;

  /// 图标名（`public` / `login` / `qr_code_2` / `assignment` / `menu_book` …），
  /// 用字符串是为了方便 JSON 持久化。
  final String icon;

  /// 这一项用哪条 UA 策略（考试手机版= mobile，PC 版= pcExam，登录= pcBrowser）。
  final UaPolicy policy;

  /// 内置项（不可删除）。
  final bool fixed;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'title': title,
        'url': url,
        'icon': icon,
        'policy': policy.name,
        'fixed': fixed,
      };

  static WebFavorite? fromJson(Object? json) {
    if (json is! Map) return null;
    final Object? url = json['url'];
    // 允许空串：内置的考试项在「还没填地址」时就是空 URL（点了再让你粘）
    if (url is! String) return null;
    return WebFavorite(
      id: (json['id'] as String?) ?? url,
      title: (json['title'] as String?) ?? url,
      url: url,
      icon: (json['icon'] as String?) ?? 'public',
      policy: _parsePolicy(json['policy']),
      fixed: json['fixed'] == true,
    );
  }

  static UaPolicy _parsePolicy(Object? name) {
    for (final UaPolicy p in UaPolicy.values) {
      if (p.name == name) return p;
    }
    return UaPolicy.follow;
  }
}

/// 收藏项的存取（持久化在 `AppStore` 的 `web.favorites` 键里）。
class WebFavorites {
  WebFavorites._();

  static const String storeKey = 'web.favorites';

  /// 内置项：**三个**（首页 / 手机端网页 / 桥测试页）。
  ///
  /// `course/phone/courselisthead` 是**带桥的手机端**课程列表（与 PC 的 mooc2-ans 是两套页面），
  /// 调它必须走手机 App UA，所以固定 `UaPolicy.mobile`。
  static List<WebFavorite> defaults() => <WebFavorite>[
        const WebFavorite(
          id: 'home',
          title: '学习通首页',
          url: 'https://i.chaoxing.com',
          icon: 'home',
          fixed: true,
        ),
        const WebFavorite(
          id: 'phone-list',
          title: '手机端网页',
          url: 'https://mooc1.chaoxing.com/mooc-ans/course/phone/courselisthead',
          icon: 'phone_android',
          policy: UaPolicy.mobile,
          fixed: true,
        ),
        const WebFavorite(
          id: 'bridge-test',
          title: '桥测试页（内置）',
          url: kBridgeTestUrl,
          icon: 'science',
          fixed: true,
        ),
      ];

  /// 用户收藏（不含内置项）。
  static List<WebFavorite> userFavorites() {
    final String raw = AppSettings.instance.favoritesJson;
    // 注意：必须是 **可变** 列表 —— add() 里会 insert；早先这里返回常量空列表，
    // 于是「收藏当前页」直接抛 Unsupported operation: Cannot add to an unmodifiable list。
    if (raw.isEmpty) return <WebFavorite>[];
    try {
      final Object? json = jsonDecode(raw);
      if (json is! List) return <WebFavorite>[];
      return <WebFavorite>[
        for (final Object? item in json)
          if (WebFavorite.fromJson(item) case final WebFavorite f) f,
      ];
    } catch (_) {
      return <WebFavorite>[];
    }
  }

  /// 全部（内置 + 用户），内置排前面。
  static List<WebFavorite> all() => <WebFavorite>[
        ...defaults(),
        ...userFavorites(),
      ];

  /// 加一个用户收藏（同 URL 去重）。
  static Future<void> add({required String title, required String url}) async {
    final List<WebFavorite> list = userFavorites();
    if (list.any((WebFavorite f) => f.url == url)) return;
    list.insert(
      0,
      WebFavorite(id: 'u-${DateTime.now().millisecondsSinceEpoch}', title: title, url: url),
    );
    await _save(list);
  }

  static Future<void> remove(String id) async {
    final List<WebFavorite> list = userFavorites()
        .where((WebFavorite f) => f.id != id)
        .toList();
    await _save(list);
  }

  static Future<void> _save(List<WebFavorite> list) => AppSettings.instance
      .setFavoritesJson(jsonEncode(list.map((WebFavorite f) => f.toJson()).toList()));
}