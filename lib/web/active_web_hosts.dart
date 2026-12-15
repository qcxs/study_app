import 'package:study_app/web/web_host.dart';

/// 当前存活的网页宿主列表（按打开顺序，最后一个 = 最上层 / 最近打开）。
///
/// 为什么需要它：cookie 读写钩子原先由每个 `WebConsolePage` 覆盖到 `Account`
/// 的单个静态字段上，多页叠加时 pop 顶层页面会把钩子清空，底层页面还活着却
/// 拿不到读写通道。这里改成宿主自己登记，读写时取最后一个，任意页面 dispose
/// 都只摘掉自己。
class ActiveWebHosts {
  ActiveWebHosts._();

  static final List<WebHost> _hosts = <WebHost>[];

  static void add(WebHost host) {
    _hosts.remove(host);
    _hosts.add(host);
  }

  static void remove(WebHost host) {
    _hosts.remove(host);
  }

  /// 最近打开的存活宿主；没有页面时为 null。
  static WebHost? get current => _hosts.isEmpty ? null : _hosts.last;

  static int get count => _hosts.length;

  /// 测试用：清空登记表。
  static void debugClear() => _hosts.clear();
}
