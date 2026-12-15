import 'package:flutter/material.dart';

import 'package:study_app/core/ui/cx_image.dart';
import 'package:study_app/core/model/user_profile.dart';

/// 用户头像：有地址就加载，加载失败/没有地址就退化成「首字」圆形块。
///
/// 为什么单独一个 widget：
///   * 头像地址可能来自页面抓取，域名不一定白名单；加载失败必须安静降级，
///     不能让一张图把整页搞崩（也方便 widget 测试走 offline 路径）。
///   * 直径 / 字体大小可变，做成参数比复制布局好。
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    this.url,
    this.name,
    this.size = 40,
    this.onTap,
  });

  /// 头像地址；空则直接走首字降级。
  final String? url;

  /// 用来生成首字的名字（空则用问号图标）。
  final String? name;

  final double size;
  final VoidCallback? onTap;

  /// 测试里关掉网络请求（默认开）。页面内不应改它。
  ///
  /// 直接转发到 [CxImage.networkEnabled]：头像和课程封面共用同一个开关，
  /// 测试里只关一处就够。
  static bool get networkEnabled => CxImage.networkEnabled;

  static set networkEnabled(bool value) => CxImage.networkEnabled = value;

  String get _initial {
    final String n = (name ?? '').trim();
    if (n.isEmpty) return '';
    return n.characters.first;
  }

  Widget _fallback(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String initial = _initial;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: initial.isEmpty
          ? Icon(Icons.person, size: size * 0.6, color: cs.onPrimaryContainer)
          : Text(
              initial,
              style: TextStyle(
                fontSize: size * 0.42,
                fontWeight: FontWeight.w600,
                color: cs.onPrimaryContainer,
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String u = (url ?? '').trim();
    Widget child;
    if (u.isEmpty || !networkEnabled) {
      child = _fallback(context);
    } else {
      child = ClipOval(
        // 走磁盘缓存：头像重启后不再重新下载（见 core/image_cache.dart）
        child: CxImage(
          url: u,
          width: size,
          height: size,
          fit: BoxFit.cover,
          // photo.chaoxing.com 有防盗链：不带 Referer 会 403（带 i.chaoxing 的 Referer 才 200）
          headers: const <String, String>{
            'Referer': 'https://i.chaoxing.com/',
          },
          // 抓不到就安静降级；不加 loadingBuilder，避免小控件里跳动
          fallback: _fallback(context),
        ),
      );
    }
    if (onTap == null) return child;
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: child,
    );
  }
}

/// 头像 + 昵称/学校两行，侧栏与设置页共用。
class UserBadge extends StatelessWidget {
  const UserBadge({
    super.key,
    this.dense = false,
    this.onTap,
    this.trailing,
  });

  final bool dense;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final UserProfileStore store = UserProfileStore.instance;
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, Widget? child) {
        final UserProfile p = store.profile;
        final String name = store.displayName;
        final String sub = p.school.isNotEmpty
            ? p.school
            : (p.uid.isNotEmpty ? 'uid ${p.uid}' : '未登录');
        final double avatarSize = dense ? 32 : 44;
        return InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: dense ? 4 : 6,
              vertical: dense ? 4 : 8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                UserAvatar(url: store.avatarUrl, name: name, size: avatarSize),
                if (!dense) ...<Widget>[
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
                if (trailing != null) ...<Widget>[
                  const SizedBox(width: 8),
                  trailing!,
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}