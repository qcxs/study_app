import 'dart:async';

import 'package:flutter/material.dart';

import 'package:study_app/app/app_tabs.dart';
import 'package:study_app/app/open_page.dart';
import 'package:study_app/app/shell_actions.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/ua/cx_target.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/features/course/course_grid.dart';

/// 课程 tab：**原生列表**。
///
/// 数据：`mooc1-api.chaoxing.com/mycourse/backclazzdata`。列表用**导读式瀑布流**卡片
/// （见 `course_grid.dart` / `course_card.dart`）。
///
/// 缓存与增量：
///   * 冷启动**先读盘出缓存**（同步，不等网络），再把列表原地刷成最新的；
///   * 十分钟内再进来直接命中缓存，不打网络；下拉刷新才强刷；
///   * 刷回来的结果与缓存做 diff，**只有真变化才重建列表**（否则保持原对象，
///     Grid 不重排、滚动位置不丢）；网络失败也保留已有列表，只挂一条提示。
///
/// 点卡片进课程首页（原生页面：作业 / 考试 / 资料 / 章节 / 更多）——
/// 课程**列表**是原生的，课程**内容**是 H5，与官方一致。
///
/// 没登录时不发请求，直接引导去「我的」登录（那里是唯一的登录入口）。
class CourseTab extends StatefulWidget {
  const CourseTab({super.key});

  @override
  State<CourseTab> createState() => _CourseTabState();
}

class _CourseTabState extends State<CourseTab> {
  CourseListResult _result = CourseListResult.empty;

  /// 正在打网络（和「有没有内容」分开：有缓存时不该把列表换成骨架屏）。
  bool _refreshing = false;

  /// 上一次看到的活动账号 uid：同一账号的 cookie 刷新不必重排课程。
  String _lastUid = '';

  @override
  void initState() {
    super.initState();
    _lastUid = Account.instance.uid;
    Account.instance.addListener(_onAccountChanged);
    // 先出缓存：读盘是同步的，冷启动第一帧就有课
    _result = CourseService.cached() ?? CourseListResult.empty;
    if (Account.instance.loggedIn) unawaited(_refresh());
  }

  @override
  void dispose() {
    Account.instance.removeListener(_onAccountChanged);
    super.dispose();
  }

  void _onAccountChanged() {
    if (!mounted) return;
    final String uid = Account.instance.uid;
    if (uid == _lastUid) {
      // 同一账号只刷新了 cookie（例如页面自动保存），不重排课程列表。
      setState(() {});
      return;
    }
    final String previous = _lastUid;
    _lastUid = uid;
    if (Account.instance.loggedIn) {
      // 刚登录 / 换号：入口 token 与列表都要重来（缓存按 uid 隔离）。
      // 先把 _result 换成**新账号**的缓存（没有就是空），绝不能让旧账号的课表留在屏上；
      // 随后 replace=true 保证网络结果一定覆盖。
      CourseService.clearLinksCache();
      setState(() => _result = CourseService.cached() ?? CourseListResult.empty);
      unawaited(_refresh(force: true, replace: true));
    } else {
      unawaited(CourseService.clearCache(uid: previous));
      setState(() => _result = CourseListResult.empty);
    }
  }

  /// 取数据。[force] = 下拉刷新（必打网络），否则可能直接命中缓存。
  /// [replace] = 无条件用网络结果覆盖（换号时必须，否则 diff 为空会让旧列表留在屏上）。
  Future<void> _refresh({bool force = false, bool replace = false}) async {
    if (_refreshing || !Account.instance.loggedIn) return;
    setState(() => _refreshing = true);
    final CourseListResult next = await CourseService.fetch(force: force);
    if (!mounted) return;
    final bool apply = replace || _shouldApply(next);
    setState(() {
      if (apply) _result = next;
      _refreshing = false;
    });
    debugPrint('[course] refresh → ${apply ? '已应用' : '无变化'}'
        '（${next.changes?.describe() ?? (next.fromCache ? '缓存命中' : '首次')}）');
  }

  /// 要不要把新结果替换进去。
  ///
  /// 关键：**没变化就不换对象** —— 换了会让整个瀑布流重排、滚动位置丢失，
  /// 也就是用户感知到的"全量刷新"。
  bool _shouldApply(CourseListResult next) {
    if (_result.isEmpty) return true;
    if (next.error != _result.error) return true;
    final CourseDiff? d = next.changes;
    if (d != null && d.isNotEmpty) return true;
    // 首次拿到网络结果也换一次，把 fetchedAt / 提示更新掉
    return !next.fromCache && _result.fromCache;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool loggedIn = Account.instance.loggedIn;
    final bool hasCourses = _result.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('课程'),
        actions: <Widget>[
          if (loggedIn && hasCourses)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text('${_result.courses.length + _result.teaching.length} 门',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                    if (_result.fromCache)
                      Text('缓存 ${_result.ageLabel}',
                          style: TextStyle(fontSize: 10, color: cs.outline)),
                  ],
                ),
              ),
            ),
          if (loggedIn)
            IconButton(
              tooltip: '刷新',
              icon: const Icon(Icons.refresh),
              onPressed: _refreshing ? null : () => _refresh(force: true),
            ),
          // 固定入口：扫一扫 + 账号头像（与侧栏同名入口行为一致）
          const ShellScanButton(),
          const ShellAccountButton(),
        ],
        bottom: _refreshing && hasCourses
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: loggedIn
          ? RefreshIndicator(
              onRefresh: () => _refresh(force: true),
              child: Column(
                children: <Widget>[
                  if (_result.error != null && hasCourses)
                    _staleBanner(context, _result.error!),
                  Expanded(child: _buildBody(context)),
                ],
              ),
            )
          : _buildLoginGate(context),
    );
  }

  /// 「刷新失败但还有旧列表」时的一条提示（不把列表清空）。
  Widget _staleBanner(BuildContext context, String error) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: cs.errorContainer,
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Row(
        children: <Widget>[
          Icon(Icons.cloud_off, size: 16, color: cs.onErrorContainer),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '刷新失败，显示缓存（$error）',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: cs.onErrorContainer),
            ),
          ),
          TextButton(
            onPressed: _refreshing ? null : () => _refresh(force: true),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  /// 未登录：不发请求，直接引导去「我的」。
  Widget _buildLoginGate(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        const InfoBanner(
          icon: Icons.lock_outline,
          title: '先登录',
          text: '课程列表要用登录态取。去「我的」登录一次，回来这里就是你的课表。',
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            FilledButton.icon(
              icon: const Icon(Icons.person, size: 16),
              label: const Text('去我的登录'),
              onPressed: AppTabs.selectProfile,
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.public, size: 16),
              label: const Text('网页版课程'),
              onPressed: () => openCxTarget(context, CxTargets.home),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '当前：${Account.instance.describe()}',
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    // 只有「真的一次都没有数据」才显示骨架屏；刷新中保留旧内容
    if (_refreshing && _result.isEmpty && _result.error == null) {
      return const CourseGridSkeleton();
    }

    if (_result.error != null && _result.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          InfoBanner(
            icon: Icons.cloud_off,
            title: '课程列表没拉下来',
            text: '${_result.error}',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.tonalIcon(
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试'),
                onPressed: _refreshing ? null : () => _refresh(force: true),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.public, size: 16),
                label: const Text('用网页打开课程'),
                onPressed: () => openCxTarget(context, CxTargets.home),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _diag(context),
        ],
      );
    }

    if (_result.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          const InfoBanner(
            icon: Icons.school_outlined,
            title: '没有课程',
            text: '接口返回了空列表。确认这个账号真的选了课 / 教了课，或下拉刷新再看。',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.public, size: 16),
            label: const Text('用网页打开课程'),
            onPressed: () => openCxTarget(context, CxTargets.home),
          ),
        ],
      );
    }

    return CourseGrid(
      courses: _result.courses,
      folders: _result.folders,
      teaching: _result.teaching,
      onTeachingTap: (CourseItem item) => openApkPage(
        context,
        title: item.title,
        // 教师条目 clazzId=0：先到「班级列表」再进课程（与官方手机版一致）
        url: item.openUrl,
      ),
    );
  }

  Widget _diag(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('诊断',
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text('uid=${Account.instance.uid.isEmpty ? '（未登录）' : Account.instance.uid}',
              style: const TextStyle(fontSize: 11)),
          Text('cookie 字段：${Account.instance.cookie.isEmpty ? 0 : Account.instance.cookie.split(';').length}',
              style: const TextStyle(fontSize: 11)),
          SelectableText(
            CourseService.listUri().toString(),
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
