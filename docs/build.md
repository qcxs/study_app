---
title: 构建与运行
description: study_app 的构建运行、测试与 GitHub Actions 打包说明：环境要求、本地命令、Android / Windows 产物、版本规则与可选正式签名。
---

# 构建与运行

## 环境要求

- Flutter 3.44+（Dart 3.12+）；
- Windows 构建需要 Visual Studio 的 C++ 桌面开发工具与 WebView2 Runtime；
- Android 构建需要 Android SDK、JDK 17 与设备 / 模拟器；
- 仅验证桥脚本时可使用 Node.js。

## 本地命令

```bash
flutter pub get
flutter run -d windows      # 桌面（WebView2）
flutter run -d <android>    # Android
flutter analyze
flutter test
node tool/smoke_bridge.js   # 注入脚本冒烟（不需要 Flutter）
```

## GitHub Actions 打包

仓库内置 `.github/workflows/release.yml`，在 Actions 页手动触发（Run workflow）：

| 输入 | 说明 |
|---|---|
| `tag` | 发布 tag（如 `v1.0.0`）。有值 → 构建后发布到该 tag 的 GitHub Release；留空 → 仅测试打包，产物在本次运行页面下载 |
| `build_android` | 构建 Android APK（按 ABI 拆分：arm64-v8a / armeabi-v7a / x86_64） |
| `build_windows` | 构建 Windows 便携版 zip |

- **版本号**：版本名取 `tag`（去掉 `v` 前缀；留空则读 `pubspec.yaml` 的 `version`）并追加 9 位 commit hash（如 `1.0.0-a1b2c3d4e`）；build 号为 git 提交总数。
- **产物**：`study_app_android_<版本>_<abi>.apk`、`study_app_windows_<版本>_x64_portable.zip`；每次运行的 Job Summary / 日志会列出文件大小与 SHA256。
- **Android 正式签名（可选，仅 `tag` 非空时尝试）**：在仓库 Secrets 配置 `SIGN_KEYSTORE_BASE64`（keystore 文件 Base64）、`KEYSTORE_PASSWORD`、`KEY_ALIAS`、`KEY_PASSWORD`。未配置时回退 debug 签名（不同次构建证书不同，不能互相覆盖安装）。
- **本地正式签名**：把 keystore 放到 `android/app/key.jks`，并写 `android/key.properties`（`storeFile=key.jks`、`storePassword`、`keyAlias`、`keyPassword` 四项）；这两个文件已被 `.gitignore` 忽略。

## 发布文档站

本项目文档站与客户端同仓，位于 `docs/`。本地预览与构建：

```bash
npm install
npm run docs:dev        # 本地预览
npm run docs:build      # 构建到 docs/.vitepress/dist
npm run docs:preview    # 预览构建产物
```

推送到 `main` 且修改了 `docs/**` 时，`.github/workflows/deploy.yml` 会构建并部署到 GitHub Pages。首次使用需在仓库 Settings → Pages 中把 Source 设为 **GitHub Actions**。

## 调试提示

- 使用 debug 构建可获得 `ext.cxapp.*` 调试控制面与 VM Service 地址 beacon；
- Release 构建默认关闭调试控制面与调试端口，详见[控制台与调试](/console-debug)。

更多问题见[常见问题与已知限制](/faq)。
