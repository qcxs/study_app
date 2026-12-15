import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:study_app/core/settings/app_settings.dart';

/// 一条「用户脚本」：随桥脚本一起在 `AT_DOCUMENT_START` 注入的额外 JS。
///
/// 与 `assets/bridge/cx_bridge.js` 的分工：
///   * 桥脚本 = 宿主能力（必须在，页面靠它认客户端）；
///   * 用户脚本 = **可关的实验性补丁**（解页面限制、改页面行为），
///     放 `assets/inject/`，设置页逐个开关，落盘在 `AppSettings`。
///
/// 注入顺序：`__CX_SHELL_CONFIG__` → 桥脚本 → 用户脚本。都由
/// `WebConsolePage._buildInitScript` 拼成一段，交给 `WebHost.setInitScript`
/// （`initialUserScripts(AT_DOCUMENT_START)` + 立即求值一次）。
class UserScript {
  const UserScript({
    required this.id,
    required this.title,
    required this.desc,
    required this.asset,
    this.hostSuffixes = const <String>[],
    this.defaultEnabled = true,
  });

  /// 稳定 id（落盘用，别改）。
  final String id;

  /// 设置页标题。
  final String title;

  /// 设置页说明（一句话讲清「解什么限制 / 有什么代价」）。
  final String desc;

  /// `assets/` 下的路径。
  final String asset;

  /// 生效域名后缀（含子域）；空列表 = 所有页面都注入。
  final List<String> hostSuffixes;

  /// 默认是否开启（用户改过之后以落盘的为准）。
  final bool defaultEnabled;

  /// 这条脚本是否该注入到 [url]。
  bool matches(String url) {
    if (hostSuffixes.isEmpty) return true;
    final String host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    if (host.isEmpty) return false;
    for (final String s in hostSuffixes) {
      if (host == s || host.endsWith('.$s')) return true;
    }
    return false;
  }
}

/// 用户脚本注册表 + 组装。
class UserScripts {
  UserScripts._();

  /// 注册表。新增脚本 = 放一个 js 进 `assets/inject/` + 这里加一条。
  static const List<UserScript> all = <UserScript>[
    UserScript(
      id: 'exam_unlock_paste',
      title: '考试页解除「只能录入不能粘贴」',
      desc: '清空 UEditor 的 beforepaste 拦截（editorPaste 会清空待插入 html 并弹 toast），'
          '顺带关掉 disablePasteImage。只动粘贴这一处，不改 #allowPaste。',
      asset: 'assets/inject/exam_unlock_paste.js',
      hostSuffixes: <String>['chaoxing.com', 'edu.cn'],
    ),
  ];

  static UserScript? byId(String id) {
    for (final UserScript s in all) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// 默认开启的 id 列表（首次启动 / 没落过盘时用）。
  static List<String> defaults() =>
      <String>[for (final UserScript s in all) if (s.defaultEnabled) s.id];

  /// 从落盘值解析启用集合。
  ///
  /// 空串 = 从没设置过 → [defaults]；`-`（[AppSettings.injectNoneMarker]）= 全关；
  /// 其它 = 逗号分隔的 id（未知 id 自动丢弃）。
  static Set<String> resolveEnabled(String raw) {
    if (raw.isEmpty) return defaults().toSet();
    if (raw == AppSettings.injectNoneMarker) return <String>{};
    return <String>{
      for (final String id in raw.split(','))
        if (byId(id.trim()) != null) id.trim(),
    };
  }

  /// 当前启用集合（读 [AppSettings]）。
  static Set<String> enabledNow() =>
      resolveEnabled(AppSettings.instance.injectScriptsRaw);

  /// 开关一条并落盘。
  static Future<void> setEnabled(String id, bool on) async {
    final Set<String> next = enabledNow();
    if (on) {
      next.add(id);
    } else {
      next.remove(id);
    }
    await AppSettings.instance.setInjectScriptsRaw(
      next.isEmpty ? AppSettings.injectNoneMarker : next.join(','),
    );
  }

  /// 恢复默认（清掉落盘值）。
  static Future<void> resetEnabled() =>
      AppSettings.instance.setInjectScriptsRaw('');

  static Future<String> _loadAsset(String asset) => rootBundle.loadString(asset);

  /// 拼出要注入的那一段 JS。
  ///
  /// [enabledIds] 是用户开启的 id 集合；只有「开启 + 命中域名」的才注入。
  /// [load] 便于单测注入假资源。
  static Future<String> compose({
    required String url,
    required Set<String> enabledIds,
    Future<String> Function(String asset)? load,
  }) async {
    final Future<String> Function(String asset) loader = load ?? _loadAsset;
    final List<String> injected = <String>[];
    final StringBuffer body = StringBuffer();

    for (final UserScript s in all) {
      if (!enabledIds.contains(s.id) || !s.matches(url)) continue;
      String src;
      try {
        src = await loader(s.asset);
      } catch (e) {
        // 资源缺失不该拖垮整页：记一笔，继续注入后面的
        injected.add('${s.id}!load-failed');
        continue;
      }
      injected.add(s.id);
      body
        ..writeln('/* === [cx-inject] ${s.id} · ${s.title} === */')
        ..writeln('(function () {')
        ..writeln('  try {')
        ..writeln(src)
        ..writeln(r'  } catch (e) { try { console.warn("[cx-inject] ' +
            s.id +
            r' 注入失败", e); } catch (_) {} }')
        ..writeln('})();');
    }

    // 标记：即便一条都没注入也写，方便从控制台确认「注入层跑过了」
    return 'window.__CX_INJECT__ = {ids: ${jsonEncode(injected)}, at: Date.now()};\n'
        '${body.toString()}';
  }

  /// 一句话描述（日志 / 控制台信息面板用）。
  static String describe(Set<String> enabledIds) {
    final List<String> on = <String>[
      for (final UserScript s in all)
        if (enabledIds.contains(s.id)) s.title,
    ];
    if (on.isEmpty) return '无';
    return '${on.length}/${all.length} 启用（${on.join('、')}）';
  }
}