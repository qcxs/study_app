import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/platform/local_env.dart';
import 'package:study_app/core/platform/native_channel.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/web/web_host.dart';

/// 运行环境：平台 / WebView 后端 / 存储位置与落盘状态。
class EnvGroup extends StatelessWidget {
  const EnvGroup({super.key});

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.memory,
      title: '平台与存储',
      children: <Widget>[
        KvRow('平台', Theme.of(context).platform.name, labelWidth: 78),
        KvRow('WebView 后端', webHostBackendName, labelWidth: 78),
        KvRow(
          '本机实测环境',
          LocalEnv.enabled ? '已注入（UA + 登录态）' : '未注入（用设置里的 UA）',
          labelWidth: 78,
        ),
        KvRow('登录态', Account.instance.describe(), labelWidth: 78),
        const Divider(),
        Text('存储', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        FutureBuilder<String?>(
          future: AppPaths.filePath(AppStore.dbFileName),
          builder: (BuildContext context, AsyncSnapshot<String?> snap) {
            final String? path = snap.data;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                KvRow(
                  '设置文件',
                  path ?? '内存态（本平台没有可用数据目录）',
                  mono: true,
                  labelWidth: 78,
                ),
                KvRow(
                  '会话文件',
                  NativeChannel.supported
                      ? '账号列表：study_app.db · 当前会话镜像：cx_session.json（App 私有目录）'
                      : '账号列表：study_app.db · 当前会话镜像：cx_session.json（%APPDATA%\\study_app）',
                  labelWidth: 78,
                ),
                KvRow(
                  'cookie 读取',
                  NativeChannel.supported
                      ? '原生 CookieManager（含 HttpOnly）'
                      : 'WebView2 → CDP Network.getAllCookies（含 HttpOnly）',
                  labelWidth: 78,
                ),
                const KvRow(
                  '存储方式',
                  'sembast 单库（study_app.db）；cx_session.json 只镜像当前会话',
                  labelWidth: 78,
                ),
                KvRow(
                  '落盘状态',
                  AppStore.instance.persistent ? '已启用' : '未启用（设置会随重启丢失）',
                  labelWidth: 78,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
