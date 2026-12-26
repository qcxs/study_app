import 'package:flutter/material.dart';

import 'package:study_app/app/open_page.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_materials.dart';
import 'package:study_app/core/api/course_more.dart';
import 'package:study_app/core/ui/async_view.dart';

/// 资料取数函数签名（页面可注入，测试不联网）。
typedef MaterialsFetch = Future<MaterialsPageResult> Function(
  CourseIdentity item, {
  String rootId,
  String keyword,
  int pageNum,
});

Future<MaterialsPageResult> _defaultMaterialsFetch(
  CourseIdentity item, {
  String rootId = '',
  String keyword = '',
  int pageNum = 1,
}) =>
    CourseMaterialsService.fetch(
      item,
      rootId: rootId,
      keyword: keyword,
      pageNum: pageNum,
    );

class _Crumb {
  const _Crumb(this.rootId, this.name);

  final String rootId;
  final String name;
}

/// 课程资料页（原生）。
///
/// 数据：`phone/data/student-datalist`（见 `core/api/course_materials.dart`）。
/// 与官方客户端同一套口径：
///   * 根目录 `rootId=-1`；
///   * 文件夹（`cataid == 100000017`）点进去 → 用 `content.cfid` 作为新的 `rootId`；
///   * 搜索走 `require`，只在当前目录内搜索；
///   * 普通资料能拿到 http(s) 地址的（网页 / 笔记 / 微课 / 网盘直链…）直接在应用内打开，
///     其余类型给出说明并引导到网页版资料页。
class CourseMaterialsPage extends StatefulWidget {
  const CourseMaterialsPage({super.key, required this.item, this.fetch});

  final CourseItem item;

  /// 测试注入；为空时走 [CourseMaterialsService.fetch]。
  final MaterialsFetch? fetch;

  @override
  State<CourseMaterialsPage> createState() => _CourseMaterialsPageState();
}

class _CourseMaterialsPageState extends State<CourseMaterialsPage> {
  final List<_Crumb> _crumbs = <_Crumb>[const _Crumb('', '资料')];
  final TextEditingController _searchCtl = TextEditingController();

  MaterialsPageResult _data = MaterialsPageResult.empty;
  bool _loading = true;
  bool _loadingMore = false;
  bool _openingWeb = false;
  String _keyword = '';

  /// 请求序号：切换目录/搜索后旧请求回来直接丢弃。
  int _seq = 0;

  MaterialsFetch get _fetch => widget.fetch ?? _defaultMaterialsFetch;
  String get _rootId => _crumbs.last.rootId;
  bool get _atRoot => _crumbs.length <= 1;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _reload({bool clear = false}) async {
    final int seq = ++_seq;
    setState(() {
      _loading = true;
      _loadingMore = false;
      if (clear) _data = MaterialsPageResult.empty;
    });
    final MaterialsPageResult r = await _fetch(
      widget.item,
      rootId: _rootId,
      keyword: _keyword,
      pageNum: 1,
    );
    if (!mounted || seq != _seq) return;
    setState(() {
      _data = r;
      _loading = false;
    });
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_data.hasMore) return;
    final int seq = _seq;
    final int nextPage = _data.page + 1;
    setState(() => _loadingMore = true);
    final MaterialsPageResult r = await _fetch(
      widget.item,
      rootId: _rootId,
      keyword: _keyword,
      pageNum: nextPage,
    );
    if (!mounted || seq != _seq) return;
    if (r.error != null) {
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('加载更多失败：${r.error}')),
      );
      return;
    }
    setState(() {
      if (r.items.isEmpty) {
        // 服务端说还有、实际已经取不到新条目：停止继续翻页。
        _data = _data.copyWith(total: _data.items.length);
      } else {
        _data = CourseMaterialsService.appendPage(_data, r);
      }
      _loadingMore = false;
    });
  }

  void _enterFolder(MaterialItem m) {
    setState(() {
      _crumbs.add(_Crumb(m.folderRootId, m.folderName));
      _keyword = '';
      _searchCtl.clear();
    });
    _reload(clear: true);
  }

  void _goUp() {
    if (_atRoot) return;
    setState(() => _crumbs.removeLast());
    _reload(clear: true);
  }

  void _jumpToCrumb(int index) {
    if (index >= _crumbs.length - 1) return;
    setState(() => _crumbs.removeRange(index + 1, _crumbs.length));
    _reload(clear: true);
  }

  void _submitSearch(String value) {
    FocusScope.of(context).unfocus();
    final String kw = value.trim();
    if (kw == _keyword) return;
    setState(() => _keyword = kw);
    _reload(clear: true);
  }

  void _clearSearch() {
    if (_keyword.isEmpty && _searchCtl.text.isEmpty) return;
    _searchCtl.clear();
    setState(() => _keyword = '');
    _reload(clear: true);
  }

  Future<void> _openItem(MaterialItem m) async {
    final String url = m.openUrl;
    if (url.isNotEmpty) {
      await openApkPage(context, title: m.dataName, url: url);
      return;
    }
    if (!mounted) return;
    final bool? goWeb = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final ColorScheme cs = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  m.dataName,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '类型：${m.typeLabel}',
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Text(
                  '这种类型的资料暂不支持在应用内直接打开，可以在网页版资料页查看。',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                  icon: const Icon(Icons.public, size: 18),
                  label: const Text('用网页打开资料页'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (goWeb == true && mounted) await _openWeb();
  }

  /// 网页版资料页：沿用「更多」面板里的 v2 深链（`dataname == zl` 的 `pageHeader`）。
  Future<void> _openWeb() async {
    if (_openingWeb) return;
    setState(() => _openingWeb = true);
    final CourseMoreResult more = await CourseMoreService.fetch(widget.item);
    if (!mounted) return;
    setState(() => _openingWeb = false);
    if (more.v2Base.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('网页版打不开：${more.error ?? '未知原因'}')),
      );
      return;
    }
    CourseMoreEntry? zl;
    for (final CourseMoreEntry e in more.entries) {
      if (e.dataname == 'zl') {
        zl = e;
        break;
      }
    }
    final String url = CourseMoreService.deepUrl(more.v2Base, zl?.pageHeader ?? 3);
    await openApkPage(
      context,
      title: '${widget.item.title} · 资料（网页）',
      url: url,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String subtitle = _keyword.isEmpty
        ? widget.item.title
        : '${widget.item.title} · 搜索「$_keyword」';
    return PopScope(
      canPop: _atRoot,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _goUp();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _atRoot
              ? null
              : IconButton(
                  tooltip: '返回上级文件夹',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _goUp,
                ),
          title: Text(
            _crumbs.last.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(22),
            child: Padding(
              padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
            ),
          ),
          actions: <Widget>[
            IconButton(
              tooltip: '在网页中打开资料',
              onPressed: _openingWeb ? null : _openWeb,
              icon: _openingWeb
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.public_outlined),
            ),
            IconButton(
              tooltip: '刷新资料',
              onPressed: _loading ? null : () => _reload(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: TextField(
                controller: _searchCtl,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                onSubmitted: _submitSearch,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '搜索当前目录的资料',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _searchCtl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: _clearSearch,
                        ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            if (!_atRoot) _buildCrumbs(cs),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _reload(),
                child: _buildContent(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCrumbs(ColorScheme cs) {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: _crumbs.length,
        separatorBuilder: (BuildContext context, int index) =>
            Icon(Icons.chevron_right, size: 16, color: cs.outline),
        itemBuilder: (BuildContext context, int i) {
          final bool current = i == _crumbs.length - 1;
          return Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: current ? null : () => _jumpToCrumb(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text(
                  _crumbs[i].name,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: current ? cs.onSurface : cs.primary,
                    fontWeight: current ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final bool firstLoading = _loading && _data.items.isEmpty;
    final String? error =
        (!_loading && _data.items.isEmpty) ? _data.error : null;
    return AsyncView(
      loading: firstLoading,
      error: error,
      isEmpty: !_loading && error == null && _data.items.isEmpty,
      onRetry: () => _reload(clear: true),
      errorTitle: '资料没拉下来',
      emptyTitle: _keyword.isEmpty ? '这个文件夹是空的' : '没有找到相关资料',
      emptyText: _keyword.isEmpty
          ? '老师还没有在这个目录下放资料。'
          : '换个关键词，或回到网页版资料页看看。',
      extraAction: OutlinedButton.icon(
        onPressed: _openingWeb ? null : _openWeb,
        icon: const Icon(Icons.public, size: 16),
        label: const Text('用网页打开'),
      ),
      builder: (BuildContext context) => ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _data.items.length + 2,
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) return _buildHeader(context);
          if (index == _data.items.length + 1) return _buildFooter(context);
          return _buildItem(context, _data.items[index - 1]);
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int total = _data.total > 0 ? _data.total : _data.items.length;
    final String text = _keyword.isEmpty
        ? '共 $total 项${_data.total > _data.items.length ? ' · 已加载 ${_data.items.length}' : ''}'
        : '找到 $total 条 · 「$_keyword」';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Row(
        children: <Widget>[
          Icon(
            _keyword.isEmpty ? Icons.folder_open_outlined : Icons.search,
            size: 15,
            color: cs.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
          if (_loading)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    if (_data.hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Center(
          child: _loadingMore
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : OutlinedButton(
                  onPressed: _loadMore,
                  child: Text('加载更多（已加载 ${_data.items.length}/${_data.total}）'),
                ),
        ),
      );
    }
    if (_data.items.isEmpty) return const SizedBox(height: 12);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Text(
        '已显示全部 ${_data.items.length} 项',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11.5, color: cs.outline),
      ),
    );
  }

  Widget _buildItem(BuildContext context, MaterialItem m) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool folder = m.isFolder;
    final bool link = !folder && m.openUrl.isNotEmpty;
    final String sub = folder
        ? (m.subsCount > 0 ? '文件夹 · ${m.subsCount} 项' : '文件夹')
        : m.typeLabel;
    return ListTile(
      key: ValueKey<String>('material:${m.listKey}'),
      leading: Icon(
        folder
            ? Icons.folder_outlined
            : (link ? Icons.link : _iconForType(m)),
        size: 22,
        color: folder || link ? cs.primary : cs.onSurfaceVariant,
      ),
      title: Text(
        m.dataName,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: Text(
        sub,
        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
      ),
      trailing: folder
          ? Icon(Icons.chevron_right, size: 18, color: cs.outline)
          : (link
              ? Icon(Icons.open_in_new, size: 16, color: cs.outline)
              : Icon(Icons.chevron_right, size: 18, color: cs.outlineVariant)),
      onTap: folder ? () => _enterFolder(m) : () => _openItem(m),
    );
  }

  static IconData _iconForType(MaterialItem m) {
    final String t = '${m.cataName} ${m.dataName}'.toLowerCase();
    if (t.contains('视频') || t.endsWith('.mp4') || t.endsWith('.mov')) {
      return Icons.videocam_outlined;
    }
    if (t.contains('音频') || t.endsWith('.mp3') || t.endsWith('.m4a')) {
      return Icons.audiotrack_outlined;
    }
    if (t.contains('图片') || t.contains('图像') || t.endsWith('.png')) {
      return Icons.image_outlined;
    }
    if (t.contains('笔记')) return Icons.edit_note_outlined;
    if (t.contains('网页') || t.contains('链接')) return Icons.public_outlined;
    if (t.contains('直播')) return Icons.live_tv_outlined;
    if (t.contains('试卷') || t.contains('测验')) return Icons.quiz_outlined;
    return Icons.description_outlined;
  }
}
