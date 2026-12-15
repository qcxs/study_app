/// 一个已保存的学习通账号。
///
/// 多账号的真源：`Account` 持有 `List<AccountEntry>`，按 [uid] 去重；
/// 「当前账号」只是列表里 [Account.activeUid] 指向的那一条。
///
/// 账号资料（昵称/头像/学校）也挂在这里：学习通没有取资料的接口，
/// 只能靠页面 DOM 推上来，落到账号上才不会切号后串到别人。
class AccountEntry {
  const AccountEntry({
    required this.uid,
    this.name = '',
    this.avatar = '',
    this.school = '',
    this.uname = '',
    this.fid = '',
    this.cookie = '',
    this.ssoCid = '',
    this.ssoSecret = '',
    this.ssoAt = 0,
    this.signDeviceCode = '',
    this.savedAt = 0,
    this.lastUsedAt = 0,
    this.profileUpdatedAt = 0,
    this.expired = false,
  });

  /// 学习通 uid（cookie 里的 `_uid`），列表去重键，非空。
  final String uid;

  /// 昵称（页面推上来之前可能为空）。
  final String name;

  /// 头像地址（页面抓到；空则由 uid 拼）。
  final String avatar;

  /// 学校 / 单位。
  final String school;

  /// 用户名（学号）。
  final String uname;

  /// 单位 id。
  final String fid;

  /// 该账号的完整登录 cookie。
  final String cookie;

  /// SSO 换来的表单签名凭据（与这个账号的会话绑定）。
  final String ssoCid;
  final String ssoSecret;
  final int ssoAt;

  /// 签到设备码（Base64）：服务端用它判断「同一台设备只能签一次」。
  /// 按账号保存，换号即换码；旧数据缺失时启动补齐（见 `SignDeviceCode`）。
  final String signDeviceCode;

  final int savedAt;
  final int lastUsedAt;
  final int profileUpdatedAt;

  /// 登录过期标记（服务器明确返回未登录时打上；目前只用于展示）。
  final bool expired;

  bool get hasSso => ssoCid.isNotEmpty && ssoSecret.isNotEmpty;

  /// 列表展示名：昵称 → uid 后四位 → 未登录。
  String get displayName {
    final String n = name.trim();
    if (n.isNotEmpty) return n;
    if (uid.isEmpty) return '未登录';
    return uid.length <= 4 ? '用户 $uid' : '用户 ${uid.substring(uid.length - 4)}';
  }

  /// 设置页展示用：只露尾号。
  String get maskedUid => uid.length <= 8 ? uid : '…${uid.substring(uid.length - 8)}';

  AccountEntry copyWith({
    String? uid,
    String? name,
    String? avatar,
    String? school,
    String? uname,
    String? fid,
    String? cookie,
    String? ssoCid,
    String? ssoSecret,
    int? ssoAt,
    String? signDeviceCode,
    int? savedAt,
    int? lastUsedAt,
    int? profileUpdatedAt,
    bool? expired,
  }) {
    return AccountEntry(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      avatar: avatar ?? this.avatar,
      school: school ?? this.school,
      uname: uname ?? this.uname,
      fid: fid ?? this.fid,
      cookie: cookie ?? this.cookie,
      ssoCid: ssoCid ?? this.ssoCid,
      ssoSecret: ssoSecret ?? this.ssoSecret,
      ssoAt: ssoAt ?? this.ssoAt,
      signDeviceCode: signDeviceCode ?? this.signDeviceCode,
      savedAt: savedAt ?? this.savedAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      profileUpdatedAt: profileUpdatedAt ?? this.profileUpdatedAt,
      expired: expired ?? this.expired,
    );
  }

  /// 只清资料字段（退出登录时用），保留账号与 cookie。
  AccountEntry withoutProfile() => AccountEntry(
        uid: uid,
        cookie: cookie,
        ssoCid: ssoCid,
        ssoSecret: ssoSecret,
        ssoAt: ssoAt,
        signDeviceCode: signDeviceCode,
        savedAt: savedAt,
        lastUsedAt: lastUsedAt,
        expired: expired,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'uid': uid,
        'name': name,
        'avatar': avatar,
        'school': school,
        'uname': uname,
        'fid': fid,
        'cookie': cookie,
        'ssoCid': ssoCid,
        'ssoSecret': ssoSecret,
        'ssoAt': ssoAt,
        'signDeviceCode': signDeviceCode,
        'savedAt': savedAt,
        'lastUsedAt': lastUsedAt,
        'profileUpdatedAt': profileUpdatedAt,
        'expired': expired,
      };

  /// 宽松解析：缺字段 / 类型不对都当空值，坏数据不能把整份账号列表读废。
  factory AccountEntry.fromJson(Map<Object?, Object?> json) {
    String str(String key) {
      final Object? v = json[key];
      if (v is String) return v;
      if (v is num) return v.toString();
      return '';
    }

    int asInt(String key) {
      final Object? v = json[key];
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? 0;
      return 0;
    }

    return AccountEntry(
      uid: str('uid').trim(),
      name: str('name').trim(),
      avatar: str('avatar').trim(),
      school: str('school').trim(),
      uname: str('uname').trim(),
      fid: str('fid').trim(),
      cookie: str('cookie'),
      ssoCid: str('ssoCid').trim(),
      ssoSecret: str('ssoSecret').trim(),
      ssoAt: asInt('ssoAt'),
      signDeviceCode: str('signDeviceCode').trim(),
      savedAt: asInt('savedAt'),
      lastUsedAt: asInt('lastUsedAt'),
      profileUpdatedAt: asInt('profileUpdatedAt'),
      expired: json['expired'] == true,
    );
  }

  @override
  String toString() =>
      'AccountEntry(uid=$uid, name=$displayName, sso=$hasSso, expired=$expired)';
}
