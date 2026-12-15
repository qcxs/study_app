import 'package:flutter/material.dart';

import 'package:study_app/core/sign/sign_location.dart';

/// 网页请求定位时：弹「位置库」，让用户选一个位置。
Future<SignLocation?> showSignLocationPicker(
  BuildContext context, {
  Future<PageLocationData?> Function()? readPageLocation,
}) async {
  await SignLocationStore.instance.load();
  if (!context.mounted) return null;
  return showModalBottomSheet<SignLocation>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext c) => _LocationLibrarySheet(
      pickMode: true,
      readPageLocation: readPageLocation,
    ),
  );
}

/// 顶栏「位置库」菜单：只管理，不返回值。
Future<void> showSignLocationLibrary(
  BuildContext context, {
  Future<PageLocationData?> Function()? readPageLocation,
}) async {
  await SignLocationStore.instance.load();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext c) => _LocationLibrarySheet(
      pickMode: false,
      readPageLocation: readPageLocation,
    ),
  );
}

class _LocationLibrarySheet extends StatefulWidget {
  const _LocationLibrarySheet({required this.pickMode, this.readPageLocation});

  final bool pickMode;
  final Future<PageLocationData?> Function()? readPageLocation;

  @override
  State<_LocationLibrarySheet> createState() => _LocationLibrarySheetState();
}

class _LocationLibrarySheetState extends State<_LocationLibrarySheet> {
  String _selectedId = '';

  @override
  void initState() {
    super.initState();
    final List<SignLocation> items = SignLocationStore.instance.items;
    if (items.isNotEmpty) _selectedId = items.first.id;
  }

  Future<void> _edit([SignLocation? location]) async {
    final SignLocation? result = await showDialog<SignLocation>(
      context: context,
      builder: (BuildContext c) => _LocationEditDialog(location: location),
    );
    if (result == null) return;
    if (location == null) {
      await SignLocationStore.instance.add(result);
      if (mounted) setState(() => _selectedId = result.id);
    } else {
      await SignLocationStore.instance.update(result);
    }
  }

  /// 从当前网页读位置，并以「新增位置」弹窗预填（确认后入库）。
  Future<void> _readFromPage() async {
    final Future<PageLocationData?> Function()? reader = widget.readPageLocation;
    if (reader == null) return;
    final PageLocationData? page = await reader();
    if (!mounted) return;
    if (page == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('当前网页没有读到位置')),
      );
      return;
    }
    final SignLocation? result = await showDialog<SignLocation>(
      context: context,
      builder: (BuildContext c) => _LocationEditDialog(prefill: page),
    );
    if (result == null) return;
    await SignLocationStore.instance.add(result);
    if (mounted) setState(() => _selectedId = result.id);
  }

  Future<void> _delete(SignLocation location) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        title: const Text('删除这个位置？'),
        content: Text('${location.name}\n${location.address}'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    await SignLocationStore.instance.remove(location.id);
    if (mounted && _selectedId == location.id) {
      final List<SignLocation> items = SignLocationStore.instance.items;
      setState(() => _selectedId = items.isEmpty ? '' : items.first.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: ListenableBuilder(
        listenable: SignLocationStore.instance,
        builder: (BuildContext context, Widget? child) {
          final List<SignLocation> items = SignLocationStore.instance.items;
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.place_outlined, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('位置库', style: theme.textTheme.titleMedium),
                          Text(
                            widget.pickMode ? '网页请求定位，选择一个位置' : '新增 / 修改 / 删除 / 备注',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: items.isEmpty
                    ? const Center(child: Text('位置库为空，先新增一个'))
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (BuildContext context, int i) {
                          final SignLocation l = items[i];
                          final Widget subtitle = Text(
                            <String>[
                              if (l.address.isNotEmpty) l.address,
                              l.coordsLabel,
                              if (l.note.isNotEmpty) l.note,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          );
                          final List<Widget> trailing = <Widget>[
                            IconButton(
                              tooltip: '编辑',
                              icon: const Icon(Icons.edit_outlined, size: 20),
                              onPressed: () => _edit(l),
                            ),
                            IconButton(
                              tooltip: '删除',
                              icon: const Icon(Icons.delete_outline, size: 20),
                              onPressed: () => _delete(l),
                            ),
                          ];
                          if (!widget.pickMode) {
                            return ListTile(
                              leading: const Icon(Icons.place_outlined),
                              title: Text(l.name),
                              subtitle: subtitle,
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: trailing),
                              onTap: () => _edit(l),
                            );
                          }
                          final bool selected = _selectedId == l.id;
                          return ListTile(
                            leading: Icon(
                              selected
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: selected ? theme.colorScheme.primary : null,
                            ),
                            title: Text(l.name),
                            subtitle: subtitle,
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: trailing),
                            onTap: () => setState(() => _selectedId = l.id),
                          );
                        },
                      ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    TextButton.icon(
                      icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                      label: const Text('新增位置'),
                      onPressed: () => _edit(),
                    ),
                    if (widget.readPageLocation != null)
                      TextButton.icon(
                        icon: const Icon(Icons.travel_explore, size: 18),
                        label: const Text('读取网页'),
                        onPressed: _readFromPage,
                      ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    if (widget.pickMode)
                      FilledButton(
                        onPressed: _selectedId.isEmpty
                            ? null
                            : () => Navigator.pop(
                                  context,
                                  SignLocationStore.instance.byId(_selectedId),
                                ),
                        child: const Text('确定'),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LocationEditDialog extends StatefulWidget {
  const _LocationEditDialog({this.location, this.prefill});

  final SignLocation? location;

  /// 从网页读到的位置：作为「新增」时的预填值。
  final PageLocationData? prefill;

  @override
  State<_LocationEditDialog> createState() => _LocationEditDialogState();
}

class _LocationEditDialogState extends State<_LocationEditDialog> {
  late final TextEditingController _name;
  late final TextEditingController _lat;
  late final TextEditingController _lng;
  late final TextEditingController _address;
  late final TextEditingController _note;
  String? _error;

  @override
  void initState() {
    super.initState();
    final SignLocation? l = widget.location;
    final PageLocationData? p = widget.prefill;
    String name = l?.name ?? '';
    if (name.isEmpty && p != null && p.address.isNotEmpty) {
      name = p.address.length <= 24 ? p.address : '网页位置';
    }
    _name = TextEditingController(text: name);
    _lat = TextEditingController(
      text: (l?.latitude ?? p?.latitude)?.toString() ?? '',
    );
    _lng = TextEditingController(
      text: (l?.longitude ?? p?.longitude)?.toString() ?? '',
    );
    _address = TextEditingController(text: l?.address ?? p?.address ?? '');
    _note = TextEditingController(text: l?.note ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _lat.dispose();
    _lng.dispose();
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _name.text.trim();
    final double? lat = double.tryParse(_lat.text.trim());
    final double? lng = double.tryParse(_lng.text.trim());
    if (name.isEmpty) {
      setState(() => _error = '名称不能为空');
      return;
    }
    if (lat == null || lat < -90 || lat > 90) {
      setState(() => _error = '纬度需在 -90 ~ 90 之间');
      return;
    }
    if (lng == null || lng < -180 || lng > 180) {
      setState(() => _error = '经度需在 -180 ~ 180 之间');
      return;
    }
    final SignLocation base = widget.location ??
        SignLocation(
          id: 'l${DateTime.now().microsecondsSinceEpoch}',
          name: name,
          latitude: lat,
          longitude: lng,
        );
    Navigator.pop(
      context,
      base.copyWith(
        name: name,
        latitude: lat,
        longitude: lng,
        address: _address.text.trim(),
        note: _note.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.location == null ? '新增位置' : '编辑位置'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: '名称*', isDense: true),
            ),
            TextField(
              controller: _lat,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: const InputDecoration(labelText: '纬度*（如 39.9928）', isDense: true),
            ),
            TextField(
              controller: _lng,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: const InputDecoration(labelText: '经度*（如 116.3055）', isDense: true),
            ),
            TextField(
              controller: _address,
              decoration: const InputDecoration(labelText: '地址（可空）', isDense: true),
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: '备注（可空）', isDense: true),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}
