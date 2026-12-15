import 'package:flutter/material.dart';

/// 统一「登录」页的四种登录方式（Tab 顺序即此枚举顺序）。
enum LoginMethod {
  qr,
  password,
  web,
  cookie,
}

/// 一个登录方式在 TabBar 上的展示信息（单一真源，页面/账号管理共用）。
class LoginMethodSpec {
  const LoginMethodSpec({
    required this.method,
    required this.label,
    required this.icon,
  });

  final LoginMethod method;
  final String label;
  final IconData icon;
}

/// 4 个 Tab 的固定顺序：扫码 / 密码 / 网页 / Cookie。
const List<LoginMethodSpec> kLoginMethods = <LoginMethodSpec>[
  LoginMethodSpec(method: LoginMethod.qr, label: '扫码', icon: Icons.qr_code_2),
  LoginMethodSpec(method: LoginMethod.password, label: '密码', icon: Icons.password),
  LoginMethodSpec(method: LoginMethod.web, label: '网页', icon: Icons.public),
  LoginMethodSpec(method: LoginMethod.cookie, label: 'Cookie', icon: Icons.cookie_outlined),
];
