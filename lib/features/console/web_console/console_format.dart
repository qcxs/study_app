import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:study_app/diag/bridge_log.dart';

/// UA 太长，日志 / snackbar 里只留关键片段。
String shortUserAgent(String ua) {
  final Match? m = RegExp(r'ChaoXingStudy_[^ ]+|chaoxingExamPc_electron[^ ]*')
      .firstMatch(ua);
  if (m != null) return m.group(0)!;
  return ua.length > 42 ? '${ua.substring(0, 42)}…' : ua;
}

/// 日志级别 → 颜色（信息面板 / 日志页共用）。
Color logKindColor(LogKind kind) {
  switch (kind) {
    case LogKind.info:
      return Colors.blueGrey;
    case LogKind.request:
      return Colors.blue;
    case LogKind.reply:
      return Colors.green;
    case LogKind.probe:
      return Colors.purple;
    case LogKind.warn:
      return Colors.orange;
    case LogKind.error:
      return Colors.red;
  }
}

/// 收藏项图标名 → 图标。
IconData favoriteIcon(String name) {
  switch (name) {
    case 'home':
      return Icons.home_outlined;
    case 'login':
      return Icons.login;
    case 'qr_code_2':
      return Icons.qr_code_2;
    case 'assignment':
      return Icons.assignment_outlined;
    case 'desktop_windows':
      return Icons.desktop_windows_outlined;
    case 'menu_book':
      return Icons.menu_book;
    case 'science':
      return Icons.science_outlined;
    default:
      return Icons.public;
  }
}

/// WebView `runJsResult` 回来的值可能是带引号的 JSON 串（`"登录"`）或原始串；
/// 统一解一层引号并 trim。
String unwrapJsString(String raw) {
  final String s = raw.trim();
  if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
    try {
      final Object? v = jsonDecode(s);
      if (v is String) return v;
    } catch (_) {
      // 保持原样
    }
  }
  return s;
}

/// 用户脚本开关的指纹：id 排序后逗号拼接（设置页切换后用来判断要不要重注入）。
String injectSignatureOf(Set<String> ids) {
  final List<String> sorted = ids.toList()..sort();
  return sorted.join(',');
}
