import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/api/chapter_api.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/core/api/video_api.dart';
import 'package:study_app/features/course/video_page.dart';
import 'package:study_app/app/open_page.dart';

/// 原生章节列表（数据来自 `gas/clazz`，见 [ChapterService]）。
///
/// 为什么单独做一页：APK 的课程内容虽然是 H5，但章节树本身是原生接口，
/// 拿到「章 / 节 + 任务点 x/y + 视频附件」后就能直接进原生视频页，
/// 不再依赖 v2 页面的 SPA 路由（那条路在 WebView 里点，没法接任务点上报）。
class ChapterPage extends StatefulWidget {
  const ChapterPage({super.key, required this.item});

  final CourseItem item;

  @override
  State<ChapterPage> createState() => _ChapterPageState();
}

class _ChapterPageState extends State<ChapterPage> {
  ChapterTreeResult _result = ChapterTreeResult.empty;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    final ChapterTreeResult r = await ChapterService.fetch(widget.item);
    if (!mounted) return;
    setState(() {
      _result = r;
      _loading = false;
    });
  }

  /// 点章节 = 打开这一节的 H5 页面（与 APK 行为一致）。
  ///
  /// 页面里可能有视频、PPT、文档等多个附件；点视频时 H5 会发
  /// `CLIENT_OPEN_CHAPTER_VIDEO`，这里再接住 → 原生视频页（任务点上报）。
  /// PPT/文档等由页面自己渲染或走 `CLIENT_OPEN_URL`，不需要我们特判。
  void _openNode(ChapterNode node) {
    openApkPage(
      context,
      title: '${widget.item.title} · ${node.label.isEmpty ? node.name : node.label}',
      url: VideoService.cardsUri(widget.item, node.id).toString(),
      onNotification: (String name, Map<String, Object?> payload) {
        if (name != 'CLIENT_OPEN_CHAPTER_VIDEO') return;
        final VideoBridgeParam b = VideoBridgeParam.fromMap(payload);
        if (!b.ok) return;
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => VideoPage(
            item: widget.item,
            chapter: node,
            attachment: ChapterAttachment(
              id: '',
              type: 'video',
              objectId: b.objectId,
            ),
            bridge: b,
          ),
        ));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('章节 · ${widget.item.title}',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          if (_result.ok && !_result.isEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: Text(
                  _result.jobCount > 0 ? '任务点 ${_result.jobCount}' : '',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
            ),
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _result.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_result.error != null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          InfoBanner(
            icon: Icons.cloud_off,
            title: '章节没拉下来',
            text: '${_result.error}',
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: <Widget>[
              FilledButton.tonalIcon(
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试'),
                onPressed: _loading ? null : _load,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.public, size: 16),
                label: const Text('用网页打开'),
                onPressed: () => openApkPage(
                  context,
                  title: '${widget.item.title} · 章节（网页版）',
                  url: widget.item.pageUrl(),
                ),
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
        children: const <Widget>[
          InfoBanner(
            icon: Icons.menu_book_outlined,
            title: '没有章节',
            text: '接口返回了空章节树。确认这门课有内容，或下拉刷新。',
          ),
        ],
      );
    }

    final List<ChapterNode> rows = _result.flatten();
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
      itemCount: rows.length,
      separatorBuilder: (_, _) => const Divider(height: 1, thickness: 0.4),
      itemBuilder: (BuildContext context, int index) {
        final ChapterNode node = rows[index];
        return _ChapterRow(
          node: node,
          onTap: () => _openNode(node),
        );
      },
    );
  }

  /// 探针：失败时把「身份 / 请求 / 服务端原话」摊开，免得只看到一句"没响应"。
  Widget _diag(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int cookieFields = Account.instance.cookie
        .split(';')
        .where((String s) => s.contains('='))
        .length;
    final String head = _result.bodyHead;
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
          Text('uid=${Account.instance.uid.isEmpty ? '（未登录）' : Account.instance.uid}'
              ' · cookie 字段 $cookieFields'),
          Text('HTTP ${_result.httpStatus == 0 ? '连接失败' : _result.httpStatus}'),
          SelectableText(
            ChapterService.treeUri(widget.item).toString(),
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
            maxLines: 4,
          ),
          if (head.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SelectableText(
                head,
                style: const TextStyle(fontSize: 10),
                maxLines: 5,
              ),
            ),
          const SizedBox(height: 4),
          Text(
            '提示：gas/clazz 只认手机 App UA（含 schild）；桌面 UA 会 403。'
            'cookie 里没有 _uid 说明登录态没同步进来。',
            style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.node,
    required this.onTap,
  });

  final ChapterNode node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool isChapter = node.layer <= 1;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          8.0 + (node.layer - 1).clamp(0, 3).toDouble() * 16,
          10,
          8,
          10,
        ),
        child: Row(
          children: <Widget>[
            Icon(
              isChapter ? Icons.folder_outlined : Icons.article_outlined,
              size: 20,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    node.label.isEmpty ? node.name : '${node.label}  ${node.name}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isChapter ? 14.5 : 13.5,
                      fontWeight: isChapter ? FontWeight.w600 : FontWeight.w400,
                      color: cs.onSurface,
                    ),
                  ),
                  if (node.jobCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '任务点 ${node.finishCount}/${node.jobCount}'
                        '${node.unfinishCount > 0 ? '（未完成 ${node.unfinishCount}）' : ''}',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (node.isReview)
              _chip(context, '复习', cs.tertiary)
            else if (node.jobCount > 0)
              _chip(
                context,
                node.jobDone ? '已完成' : '未完成',
                node.jobDone ? cs.primary : cs.tertiary,
              )
            else
              Icon(Icons.chevron_right, size: 18, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
    );
  }
}
