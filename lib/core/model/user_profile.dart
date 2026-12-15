import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/model/account_entry.dart';
import 'package:study_app/core/settings/app_store.dart';

/// 已登录用户的资料（昵称 / 头像 / 学校）。
///
/// 来源（按顺序）：
///   1. 页面内注入脚本 `cx_bridge.js` 抓 DOM → `host.user.update` 桥事件（首选，
///      字段最全：昵称、头像、学校、单位列表）；
///   2. 兜底：只要有 uid，头像地址可以由算法拼出来
///      （`https://photo.chaoxing.com/p/<uid>_<size>`）。
///
/// 为什么不走接口：PC 端的 SSO `userLogin.do` 依赖 PC 自己的会话（这套 cookie
/// 打过去回 `cookieStatus:lost`），而 chaoxing 也没有公开的"取资料"GET 接口。
/// 页面 DOM 是唯一稳定且已登录就能拿到的地方。
@immutable
class UserProfile {
  const UserProfile({
    required this.uid,
    this.name = '',
    this.avatar = '',
    this.school = '',
    this.uname = '',
    this.fid = '',
    this.updatedAt = 0,
  });

  final String uid;

  /// 昵称（页面上显示的 `user-name`）。
  final String name;

  /// 头像地址（`photo.chaoxing.com/p/<uid>_80` 之类）。
  final String avatar;

  /// 学校 / 单位名。
  final String school;

  /// 用户名（`uname`，如学号）。
  final String uname;

  /// 单位 id。
  final String fid;

  final int updatedAt;

  static const UserProfile empty = UserProfile(uid: '');

  bool get hasName => name.trim().isNotEmpty;

  /// 有没有可以展示的东西（名字或头像）。
  bool get visible => hasName || avatarUrl.isNotEmpty;

  /// 头像地址：优先用抓到的，抓不到就按 uid 拼。
  String get avatarUrl {
    if (avatar.isNotEmpty) return avatar;
    return avatarUrlFor(uid);
  }

  /// 头像的规范地址（`photo.chaoxing.com/p/<uid>_<size>`）。
  static String avatarUrlFor(String uid, {int size = 120}) {
    if (uid.isEmpty) return '';
    return 'https://photo.chaoxing.com/p/${uid}_$size';
  }

  UserProfile copyWith({
    String? uid,
    String? name,
    String? avatar,
    String? school,
    String? uname,
    String? fid,
    int? updatedAt,
  }) =>
      UserProfile(
        uid: uid ?? this.uid,
        name: name ?? this.name,
        avatar: avatar ?? this.avatar,
        school: school ?? this.school,
        uname: uname ?? this.uname,
        fid: fid ?? this.fid,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'uid': uid,
        'name': name,
        'avatar': avatar,
        'school': school,
        'uname': uname,
        'fid': fid,
        'updatedAt': updatedAt,
      };

  /// 宽松解析：任意来源的 map，字段缺失/类型不对都当空串。
  factory UserProfile.fromJson(Map<Object?, Object?> json, {String fallbackUid = ''}) {
    String pick(List<String> keys) {
      for (final String k in keys) {
        final Object? v = json[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
        if (v is num) return v.toString();
      }
      return '';
    }

    final String pickedUid = pick(<String>['uid', 'puid', '_uid']);

    return UserProfile(
      uid: pickedUid.isNotEmpty ? pickedUid : fallbackUid,
      name: pick(<String>['name', 'nick', 'uname', 'userName', 'user-name']),
      avatar: pick(<String>['avatar', 'pic', 'headimg', 'headPic', 'img', 'portrait']),
      school: pick(<String>['school', 'schoolname', 'unitName', 'dept']),
      uname: pick(<String>['uname', 'account', 'userName']),
      fid: pick(<String>['fid', 'unitFid']),
      updatedAt: json['updatedAt'] is int
          ? json['updatedAt']! as int
          : DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  String toString() =>
      'UserProfile(uid=$uid, name=$name, school=$school, avatar=$avatar)';
}

/// 资料仓库：**跟随当前账号**（资料存在 `AccountEntry` 上），`ChangeNotifier` 通知 UI。
///
/// 多账号下资料不能只存一份：切号必须跟着换头像/昵称。
/// 旧版 `user.profile` 会在首次加载时迁移到当时的活跃账号，然后删掉旧键。
class UserProfileStore extends ChangeNotifier {
  UserProfileStore._();

  static final UserProfileStore instance = UserProfileStore._();

  /// 旧版单份资料键（只用于迁移）。
  static const String legacyKey = 'user.profile';

  UserProfile _profile = UserProfile.empty;
  bool _loaded = false;
  bool _listening = false;

  UserProfile get profile => _profile;

  bool get loaded => _loaded;

  /// 展示名：有昵称用昵称，否则用 uid 后 4 位，再没有就"未登录"。
  String get displayName {
    if (_profile.name.isNotEmpty) return _profile.name;
    final String uid = _profile.uid.isNotEmpty ? _profile.uid : Account.instance.uid;
    if (uid.isNotEmpty) return '用户 ${uid.length <= 4 ? uid : uid.substring(uid.length - 4)}';
    return '未登录';
  }

  String get avatarUrl {
    if (_profile.avatarUrl.isNotEmpty) return _profile.avatarUrl;
    final String uid = Account.instance.uid;
    return UserProfile.avatarUrlFor(uid);
  }

  /// 冷启动：迁移旧资料 → 订阅账号变化 → 取当前账号资料。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    await _migrateLegacyProfile();
    if (!_listening) {
      Account.instance.addListener(_onAccountChanged);
      _listening = true;
    }
    _profile = _activeProfile();
    notifyListeners();
  }

  UserProfile _activeProfile() {
    final AccountEntry? e = Account.instance.activeEntry;
    if (e == null) return UserProfile.empty;
    return UserProfile(
      uid: e.uid,
      name: e.name,
      avatar: e.avatar,
      school: e.school,
      uname: e.uname,
      fid: e.fid,
      updatedAt: e.profileUpdatedAt,
    );
  }

  void _onAccountChanged() {
    final UserProfile next = _activeProfile();
    if (next.toJson().toString() == _profile.toJson().toString()) return;
    _profile = next;
    notifyListeners();
  }

  /// 把旧版唯一的一份资料迁到当前账号上，然后删掉旧键。
  Future<void> _migrateLegacyProfile() async {
    final String raw = AppStore.instance.getString(legacyKey, '');
    if (raw.isEmpty) return;
    try {
      final Object? obj = jsonDecode(raw);
      if (obj is Map) {
        final UserProfile p = UserProfile.fromJson(obj);
        if (p.uid.isNotEmpty && p.uid == Account.instance.uid) {
          await Account.instance.updateActiveProfile(
            name: p.name,
            avatar: p.avatar,
            school: p.school,
            uname: p.uname,
            fid: p.fid,
          );
        }
      }
    } catch (e) {
      debugPrint('UserProfileStore._migrateLegacyProfile failed: $e');
    }
    await AppStore.instance.set(legacyKey, null);
  }

  /// 合并一份新资料（来源：桥事件 / 手动设置）。
  ///
  /// 规则：**空字段不覆盖已有值**；来源 uid 与当前会话不一致时直接忽略
  /// （页面切换/换号瞬间的旧事件不能写到新账号上）。
  Future<UserProfile> apply(Map<Object?, Object?> data) async {
    final String cookieUid = Account.instance.uid;
    final UserProfile incoming =
        UserProfile.fromJson(data, fallbackUid: cookieUid);

    if (incoming.uid.isNotEmpty &&
        cookieUid.isNotEmpty &&
        incoming.uid != cookieUid) {
      return _profile;
    }
    if (incoming.name.isEmpty &&
        incoming.avatar.isEmpty &&
        incoming.school.isEmpty &&
        incoming.uname.isEmpty &&
        incoming.fid.isEmpty) {
      return _profile;
    }

    final UserProfile base = _activeProfile();
    final UserProfile next = base.copyWith(
      uid: base.uid.isNotEmpty ? base.uid : incoming.uid,
      name: incoming.name.isNotEmpty ? incoming.name : null,
      avatar: incoming.avatar.isNotEmpty ? incoming.avatar : null,
      school: incoming.school.isNotEmpty ? incoming.school : null,
      uname: incoming.uname.isNotEmpty ? incoming.uname : null,
      fid: incoming.fid.isNotEmpty ? incoming.fid : null,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    await Account.instance.updateActiveProfile(
      name: next.name,
      avatar: next.avatar,
      school: next.school,
      uname: next.uname,
      fid: next.fid,
    );
    _profile = next;
    notifyListeners();
    return _profile;
  }

  /// 当前账号的 uid 已经由 [Account] 维护；这里只把资料视图刷新到最新。
  Future<void> syncUid() async {
    final UserProfile next = _activeProfile();
    if (next.toJson().toString() != _profile.toJson().toString()) {
      _profile = next;
      notifyListeners();
    }
  }

  Future<void> clear() async {
    await Account.instance.clearActiveProfile();
    _profile = UserProfile.empty;
    notifyListeners();
  }

  @visibleForTesting
  void debugReset() {
    if (_listening) {
      Account.instance.removeListener(_onAccountChanged);
      _listening = false;
    }
    _profile = UserProfile.empty;
    _loaded = false;
  }
}