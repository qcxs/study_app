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
  const ChapterPage({super.key, required this.item, this.embedded = false});

  final CourseItem item;

  /// 嵌入课程页 Tab 时为 true：不画自己的 Scaffold / AppBar，只留可刷新的章节列表。
  final bool embedded;

  @override
  State<ChapterPage> createState() => _ChapterPageState();
}

class _ChapterPageState extends State<ChapterPage> {
  ChapterTreeResult _result = ChapterTreeResult.empty;
  bool _loading = false;

  // —— 阅读页「上一节 / 下一节」导航状态（官方 CLIENT_CHAPTER_CHANGE_PAGE → G5/T5/F5）——
  /// 可导航的「节」列表：优先 layer >= 2 的节，跳过章标题（layer 1）；没有节时才退回全部节点。
  List<ChapterNode> _navNodes = const <ChapterNode>[];
  int _navIndex = -1;
  ChapterNode? _currentNode;
  int _cardIndex = 0;
  int _cardTotal = 0;
  bool _navBusy = false;
  int _readerSeq = 0;
  int _activeReaderSeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    if (_loading) return;
    setState(() => _loading = true);
    final ChapterTreeResult r = await ChapterService.fetch(widget.item, force: force);
    if (!mounted) return;
    setState(() {
      _result = r;
      _loading = false;
    });
  }

  List<ChapterNode> _buildNavNodes(List<ChapterNode> rows) {
    final List<ChapterNode> sections =
        rows.where((ChapterNode n) => n.layer >= 2).toList(growable: false);
    return sections.isNotEmpty ? sections : rows;
  }

  /// 当前节点在可导航列表中的位置。
  /// 若用户点的是章标题（不在节列表里），用「它前面有多少节 - 1」定位：
  /// 下一节 = 它后面的第一节，上一节 = 它前面的最后一节。
  int _navIndexOf(ChapterNode node, List<ChapterNode> nav, List<ChapterNode> rows) {
    final int direct = nav.indexWhere((ChapterNode n) => n.id == node.id);
    if (direct >= 0) return direct;
    int before = 0;
    for (final ChapterNode r in rows) {
      if (r.id == node.id) break;
      if (r.layer >= 2) before++;
    }
    return before - 1;
  }

  /// 点章节 = 打开这一节的 H5 页面（与 APK 行为一致）。
  ///
  /// 页面里可能有视频、PPT、文档等多个附件；点视频时 H5 会发
  /// `CLIENT_OPEN_CHAPTER_VIDEO` → 原生视频页（任务点上报）。
  /// 章末「下一节 / 上一节」按钮发 `CLIENT_CHAPTER_CHANGE_PAGE`
  /// （`{optionType: 1 上一节 / 2 下一节, cardNum: 当前卡片下标}`）→ 见 [_changeChapterPage]。
  void _openNode(ChapterNode node) {
    final List<ChapterNode> rows = _result.flatten();
    final List<ChapterNode> nav = _buildNavNodes(rows);
    _navNodes = nav;
    _navIndex = _navIndexOf(node, nav, rows);
    _currentNode = node;
    _cardIndex = 0;
    _cardTotal = 0;
    _navBusy = false;
    _openReader(node, 0, replace: false);
  }

  /// 打开 / 替换章节阅读页（`replace: true` 时把当前 WebView 路由换掉，返回仍直接回章节列表）。
  void _openReader(ChapterNode node, int cardIndex, {required bool replace}) {
    final int seq = ++_readerSeq;
    _activeReaderSeq = seq;
    _currentNode = node;
    final Future<void> future = openApkPage(
      context,
      title: '${widget.item.title} · ${node.label.isEmpty ? node.name : node.label}',
      url: VideoService.cardsUri(widget.item, node.id, num: cardIndex).toString(),
      replace: replace,
      onNotification: (String name, Map<String, Object?> payload) {
        if (name == 'CLIENT_OPEN_CHAPTER_VIDEO') {
          _openChapterVideo(node, payload);
        } else if (name == 'CLIENT_CHAPTER_CHANGE_PAGE') {
          _changeChapterPage(payload);
        }
      },
    );
    future.whenComplete(() {
      // 只有仍是当前阅读页时才清标记；被替换时旧页的完成回调不能清掉新页的 seq。
      if (_activeReaderSeq == seq) _activeReaderSeq = 0;
    });
  }

  void _openChapterVideo(ChapterNode node, Map<String, Object?> payload) {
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
  }

  /// 处理 H5 的「上一节 / 下一节」（`CLIENT_CHAPTER_CHANGE_PAGE`）。
  ///
  /// 官方 6.2.3：`course/h` → `ChapterDetailActivity.G5(optionType, cardNum)` →
  ///   * 同一节内有多张卡片时：`cardNum ± 1`（`ViewPager.setCurrentItem`）；
  ///   * 已是首/末卡片时：`T5` → `F5(direction)` → `ViewModel.O(±1)` 切相邻 **节**；
  ///   * 官方数据来自 `gas/knowledge?...card.fields(...).contentcard(all)`，卡片下标即 `num`
  ///     （`ChapterCardFragment` 的 `KnowledgeCard.position`）。
  /// 本 App 每张卡片是一个独立 `WebConsolePage`（`knowledge/cards?...&num=<下标>`），
  /// 所以这里用 `pushReplacement` 换页：节内换 `num`，跨节换 `knowledgeid` 并回到 `num=0`
  /// （上一节则打开它最后一张卡片）。这样返回时直接回章节列表，不会叠一串历史。
  Future<void> _changeChapterPage(Map<String, Object?> payload) async {
    if (_navBusy) return;
    final int option = int.tryParse('${payload['optionType'] ?? ''}') ?? 0;
    if (option != 1 && option != 2) return;
    final ChapterNode? current = _currentNode;
    if (current == null || _navNodes.isEmpty) return;
    final int seq = _activeReaderSeq;
    final int reported =
        int.tryParse('${payload['cardNum'] ?? ''}') ?? _cardIndex;
    _navBusy = true;
    try {
      // 首次点按钮才去拉当前节的卡片列表（正常一节 1 张；为空则按 1 页处理）。
      int total = _cardTotal;
      if (total <= 0) {
        final KnowledgeCardsResult r =
            await ChapterService.fetchCards(widget.item, current.id);
        if (!mounted || _activeReaderSeq != seq) return;
        if (!r.ok) {
          _showNavMessage('章节切换失败：${r.error ?? '卡片列表没拉到'}');
          return;
        }
        total = r.cards.length;
        _cardTotal = total;
      }
      final int pageCount = total < 1 ? 1 : total;
      final int cur = reported < 0
          ? 0
          : (reported >= pageCount ? pageCount - 1 : reported);

      bool sameNode = false;
      int targetNodeIndex = _navIndex;
      int targetCard;
      if (option == 2) {
        if (cur + 1 < pageCount) {
          sameNode = true;
          targetCard = cur + 1;
        } else {
          targetNodeIndex = _navIndex + 1;
          targetCard = 0;
        }
      } else {
        if (cur > 0) {
          sameNode = true;
          targetCard = cur - 1;
        } else {
          targetNodeIndex = _navIndex - 1;
          targetCard = 0;
        }
      }

      if (sameNode) {
        _cardIndex = targetCard;
        _openReader(current, targetCard, replace: true);
        return;
      }
      if (targetNodeIndex < 0 || targetNodeIndex >= _navNodes.length) {
        _showNavMessage(option == 2 ? '已经是最后一节了' : '已经是第一节了');
        return;
      }

      final ChapterNode target = _navNodes[targetNodeIndex];
      int nextCard = 0;
      int nextTotal = 0;
      if (option == 1) {
        // 上一节：落到它的最后一张卡片。
        final KnowledgeCardsResult r =
            await ChapterService.fetchCards(widget.item, target.id);
        if (!mounted || _activeReaderSeq != seq) return;
        if (!r.ok) {
          _showNavMessage('章节切换失败：${r.error ?? '卡片列表没拉到'}');
          return;
        }
        nextTotal = r.cards.length;
        nextCard = nextTotal > 0 ? nextTotal - 1 : 0;
      }
      _navIndex = targetNodeIndex;
      _cardIndex = nextCard;
      _cardTotal = nextTotal;
      _currentNode = target;
      _openReader(target, nextCard, replace: true);
    } finally {
      _navBusy = false;
    }
  }

  void _showNavMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget body = RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: _buildBody(context),
    );
    if (widget.embedded) return body;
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
            onPressed: _loading ? null : () => _load(force: true),
          ),
        ],
      ),
      body: body,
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
                onPressed: _loading ? null : () => _load(force: true),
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
