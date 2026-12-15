import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:study_app/core/settings/app_store.dart';

/// 从当前网页读到的位置（用于「位置库 → 读取网页位置」）。
class PageLocationData {
  const PageLocationData({
    required this.latitude,
    required this.longitude,
    this.address = '',
  });

  final double latitude;
  final double longitude;
  final String address;

  /// 页面脚本回的是 JSON 串；数字/字符串都容忍。
  static PageLocationData? fromJson(Object? json) {
    if (json is! Map) return null;
    double? asDouble(Object? v) {
      if (v is num) return v.toDouble();
      return double.tryParse('${v ?? ''}');
    }

    final double? lat = asDouble(json['latitude']);
    final double? lng = asDouble(json['longitude']);
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return PageLocationData(
      latitude: lat,
      longitude: lng,
      address: '${json['address'] ?? ''}'.trim(),
    );
  }
}

/// 一个可选的签到位置。
class SignLocation {
  const SignLocation({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.address = '',
    this.note = '',
  });

  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final String address;
  final String note;

  String get coordsLabel =>
      '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';

  /// 页面 `CLIENT_USER_LOCATION` 需要的回包。
  Map<String, Object?> toBridgePayload() => <String, Object?>{
        'result': 1,
        'longitude': longitude,
        'latitude': latitude,
        'address': address.isEmpty ? name : address,
        'locType': 0,
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'latitude': latitude,
        'longitude': longitude,
        'address': address,
        'note': note,
      };

  SignLocation copyWith({
    String? name,
    double? latitude,
    double? longitude,
    String? address,
    String? note,
  }) {
    return SignLocation(
      id: id,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      address: address ?? this.address,
      note: note ?? this.note,
    );
  }

  factory SignLocation.fromJson(Map<Object?, Object?> json) {
    double asDouble(Object? v) {
      if (v is num) return v.toDouble();
      return double.tryParse('${v ?? ''}') ?? 0;
    }

    String str(Object? v) => v is String ? v.trim() : '${v ?? ''}'.trim();

    return SignLocation(
      id: str(json['id']),
      name: str(json['name']),
      latitude: asDouble(json['latitude']),
      longitude: asDouble(json['longitude']),
      address: str(json['address']),
      note: str(json['note']),
    );
  }
}

/// 位置库：按账号无关的本地列表，持久化在 `study_app.db` 的 `sign.locations`。
///
/// 默认给三个常用地点；用户可增删改、写备注。网页发 `CLIENT_USER_LOCATION`
/// 时弹窗让用户选一个，回给页面 `{result:1, longitude, latitude, address}`。
class SignLocationStore extends ChangeNotifier {
  SignLocationStore._();

  static final SignLocationStore instance = SignLocationStore._();

  static const String key = 'sign.locations';

  static const List<SignLocation> defaults = <SignLocation>[
    SignLocation(
      id: 'tsinghua',
      name: '清华大学',
      latitude: 40.000000,
      longitude: 116.326400,
      address: '北京市海淀区清华园',
      note: '默认位置',
    ),
    SignLocation(
      id: 'pku',
      name: '北京大学',
      latitude: 39.992800,
      longitude: 116.305500,
      address: '北京市海淀区颐和园路5号',
      note: '默认位置',
    ),
    SignLocation(
      id: 'xjtu',
      name: '西安交通大学',
      latitude: 34.246000,
      longitude: 108.983000,
      address: '陕西省西安市碑林区咸宁西路28号',
      note: '默认位置',
    ),
  ];

  List<SignLocation> _items = <SignLocation>[];
  bool _loaded = false;

  List<SignLocation> get items => List<SignLocation>.unmodifiable(_items);

  SignLocation? byId(String id) {
    for (final SignLocation l in _items) {
      if (l.id == id) return l;
    }
    return null;
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final String raw = AppStore.instance.getString(key, '');
    if (raw.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final Object? item in decoded) {
            if (item is! Map) continue;
            final SignLocation l = SignLocation.fromJson(item);
            if (l.id.isNotEmpty) _items.add(l);
          }
        }
      } catch (e) {
        debugPrint('SignLocationStore.load failed: $e');
      }
    }
    if (_items.isEmpty) {
      _items = List<SignLocation>.of(defaults);
      await _persist();
    }
    notifyListeners();
  }

  Future<void> add(SignLocation location) async {
    _items.add(location);
    await _persist();
    notifyListeners();
  }

  Future<void> update(SignLocation location) async {
    final int i = _items.indexWhere((SignLocation l) => l.id == location.id);
    if (i < 0) return;
    _items[i] = location;
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    _items.removeWhere((SignLocation l) => l.id == id);
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    await AppStore.instance.set(
      key,
      jsonEncode(_items.map((SignLocation l) => l.toJson()).toList()),
    );
  }

  /// 测试用：清空并重新播种默认位置。
  @visibleForTesting
  Future<void> debugReset() async {
    _items = <SignLocation>[];
    _loaded = false;
    await AppStore.instance.set(key, null);
    await load();
  }

  /// 测试用：从落盘数据重新加载（模拟冷启动）。
  @visibleForTesting
  Future<void> debugReload() async {
    _items = <SignLocation>[];
    _loaded = false;
    await load();
  }
}
