import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:study_app/core/platform/image_cache.dart';

/// 带磁盘缓存的图片（课程封面 / 教师头像 / 成员头像 / 用户头像统一用它）。
///
/// 实现：`cached_network_image` + [CxImageCache.manager]
/// （磁盘缓存/淘汰交给 flutter_cache_manager，见 `core/image_cache.dart`）。
///
/// 用法与 `Image.network` 基本一致，但：
///   * 重启 App 不再重新下载（磁盘命中）；
///   * 滚动时不重排、不闪白（缓存命中直接出图，`gaplessPlayback` 语义）；
///   * **加载失败一律安静降级**到 [fallback]——这些都是装饰性图片，
///     不该让一张图把页面搞崩。
class CxImage extends StatelessWidget {
  const CxImage({
    super.key,
    required this.url,
    this.headers = const <String, String>{},
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.fallback,
  });

  final String url;
  final Map<String, String> headers;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// 加载失败 / 关闭网络时的替代内容（通常是占位块）。
  final Widget? fallback;

  /// 全局网络开关（widget test 里关掉；与 [CxImageCache.networkEnabled] 同步）。
  static bool networkEnabled = true;

  static bool get _online => networkEnabled && CxImageCache.networkEnabled;

  @override
  Widget build(BuildContext context) {
    final Widget empty = fallback ?? SizedBox(width: width, height: height);
    final String u = url.trim();
    if (u.isEmpty || !_online) return empty;
    return CachedNetworkImage(
      imageUrl: u,
      cacheManager: CxImageCache.manager,
      httpHeaders: headers,
      width: width,
      height: height,
      fit: fit,
      // 列表滚动时不要淡入淡出：磁盘/内存命中应该"直接出图"
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (BuildContext context, String url) => empty,
      errorWidget: (BuildContext context, String url, Object error) {
        if (kDebugMode) debugPrint('CxImage 加载失败：$url（$error）');
        return empty;
      },
    );
  }
}
