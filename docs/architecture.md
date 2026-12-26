---
title: 技术架构
description: study_app 的技术架构：Flutter 分层、WebView 宿主、JSBridge、UA 与签名、账号会话、缓存与双端适配。
---

# 技术架构

> 目标：把「官方 App 给 H5 页面提供的运行环境」用自建代码补齐，同时把可以原生化的数据与页面尽量做成原生体验。

## 分层

```text
app/           外壳：MaterialApp、两 tab、路由、顶栏 / 侧栏入口（扫一扫、账号头像）
  │
features/      用户可见页面：课程 / 账号 / 我的 / 签到 / 扫码 / 设置 / 控制台
  │
bridge/        JSBridge 宿主侧：桥资源、分发器、按域注册的 CLIENT_* 处理器
web/           WebView 宿主抽象与平台实现（Android inappwebview / Windows）
core/          纯能力层：网络、接口、模型、账号、签名、UA、设置、平台、UI 组件
assets/        cx_bridge.js（注入脚本）、可选用户脚本
```

依赖方向是 **`app → features → core / web / bridge`**；`core / web / bridge` 不反向引用 `features / app`。业务代码统一使用 `package:` 绝对导入。

## 一次页面请求发生了什么

1. **打开页面**：`features/console` 的网页控制台创建 WebView，按页面类型选择 UA（APK 来源功能固定手机 App UA；普通网页跟随全局 UA 档位）。
2. **注入桥脚本**：`assets/bridge/cx_bridge.js` 常驻注入，建立 `window.jsBridge` 等页面侧对象，并处理反检测与 `webRequestSign` 等页面侧计算。
3. **页面发通知**：H5 调用 `jsBridge.postNotification('CLIENT_XXX', payload)`；宿主 `bridge/bridge_dispatcher.dart` 按协议名分发到 `bridge/handlers/` 下对应处理器（env / sign / user / host / notification / support）。
4. **宿主回应**：处理器读取账号、设备、Cookie 或调用原生能力后，通过桥回包给页面；需要用户参与的（扫码、定位、拍照）会弹出原生 UI。
5. **原生接口并行**：课程、章节、资料、任务等需要结构化数据的部分不经过 H5，由 `core/api/` 直接按 APK 链路请求并解析。

## 目录职责速查

| 路径 | 职责 |
|---|---|
| `lib/app/` | 应用外壳、导航、顶栏 / 侧栏固定入口 |
| `lib/features/console/` | 内置网页控制台、分段条、进度条、收藏 / 历史 / 桥测试 |
| `lib/features/course/` | 课程列表、课程首页、章节、视频、更多、成员、学习记录、资料、任务 |
| `lib/features/account/` | 统一登录页（四 tab）、网页登录页、账号切换弹窗、Cookie 登录薄壳 |
| `lib/features/scan/`、`sign/`、`profile/`、`settings/` | 扫码 / 拍照、签到相关 UI、我的、设置 |
| `lib/core/net/`、`api/`、`model/` | HTTP 客户端、请求头 / UA、Cookie 工具；各域接口与数据模型 |
| `lib/core/auth/`、`sign/`、`ua/` | 多账号会话与存储、签到协议、手机 / PC UA 算法与预设 |
| `lib/core/settings/`、`platform/` | 设置、缓存、课程已读存储、原生通道、图片缓存、本地环境开关 |
| `lib/web/`、`lib/bridge/`、`lib/features/console/` | WebView 宿主抽象、桥分发与处理器 |
| `lib/debug/`、`lib/diag/`、`lib/inject/` | 调试扩展与日志、用户脚本开关 |
| `assets/bridge/`、`assets/inject/` | 注入桥脚本与可选用户脚本 |

## UA 与接口策略

- **APK 来源功能固定手机 App UA**：课程、章节、视频、任务点、资料、任务、原生接口一律使用由算法生成的手机 App UA（包含 `(schild:...)`），不受「网页」全局 UA 档位影响。
- **全局 UA 只服务网页**：普通网页 / 登录页等按设置切换手机档或 PC 档；PC 账号密码登录页必须用 PC 客户端 UA 打开。
- **UA 尾部不能手写**：必须由 `core/ua/ua_algorithm.dart`（手机）或 `pc_ua_algorithm.dart`（PC）生成。
- **接口来源 APK 反编译优先**：列表类数据使用 JSON 接口；HTML 只用于本身就是 H5 的页面（例如课程首页里的 `enc/openc` token）。

UA 与签名的完整原理见[超星学习通修改教程 · 原理与协议](https://qcxs.github.io/chaoxing/)。

## 账号、Cookie 与缓存

- 账号以 uid 为键；资料、课程缓存、SSO 凭据互相隔离。
- Windows 端 `CookieManager` 读写不稳定，Cookie 一律经由存活 WebView 宿主读取 / 注入；按 host 同步与清理由 `web/web_cookie_sync.dart` 统一处理。
- 网页登录页按「无状态」打开：开始前清空 Cookie、不注入旧账号 Cookie，避免把旧会话误判为新登录。
- 不同数据使用不同缓存策略：任务 60 秒内存、章节树 30 分钟持久缓存、更多导航与课程信息 10 分钟内存缓存；下拉 / 按钮 / 顶栏刷新强制重拉，详见[课程与学习](/courses)。

## 双端适配

| 维度 | Android | Windows |
|---|---|---|
| WebView 宿主 | 系统 WebView（`flutter_inappwebview`） | WebView2（`webview_flutter_windows`） |
| Cookie | 平台 CookieManager + 宿主同步 | 宿主 WebView Cookie 同步 |
| 扫码 / 拍照 | `mobile_scanner` 实时扫码 + 系统相机 | `camera_windows` 抓拍 + 纯 Dart 解码 |
| 键盘 / 焦点 | 系统输入法 | WebView2 后端处理焦点、粘贴与输入法 |
| 窗口 | 移动端布局 | 窗口尺寸 / 位置持久化；`window.ini` 只记录普通窗口 |

更多功能细节见[功能总览](/features)。
