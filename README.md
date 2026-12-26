# study_app — 学习通跨平台客户端（非官方）

> 官方文档站：<https://qcxs.github.io/study_app/>（方案、功能、架构与构建说明） · 仓库：<https://github.com/qcxs/study_app>

用 Flutter 编写的学习通（`com.chaoxing.mobile`）第三方客户端，支持 **Android** 与 **Windows**。
它不修改、不劫持官方 App，而是自己搭一个网页容器，把页面需要的运行环境（桥接、UA、设备信息、签名）按官方规则补齐，
让官方 H5 像在官方 App 里一样工作；课程、章节、视频、考试、签到这类功能则直接走原生接口。

## 关于这个项目（正向实践）

学习通的第三方玩法，过去主要是**逆向**：脱壳、重打包、注入脚本，在官方 App 上修修改改。
框架是别人的，能改什么、能改多深，取决于官方留下了多少口子。

AI 时代，写代码不再是门槛，**正向**（从零自己实现一个客户端）成了一条更自由的路：

- **自定义程度高**：界面、交互、功能完全由自己决定，不必迁就官方 App 的结构；
- **理解更深**：页面依赖的运行环境都要自己实现一遍，做过之后，对学习通的工作方式会比只看逆向结论清楚得多；
- **维护自主**：官方更新时不必重走改包流程，只需跟着接口变化调整。

本项目就是这条路线的证明：不靠改包、不靠 hook，也能做出一个用起来顺手的学习通客户端。

## 已实现的功能

- **信息架构**：两 tab（**课程** / **我的**）；设置是独立页；统一登录页（扫码 / 密码 / 网页 / Cookie 四 tab，宽/窄屏自适应）+ 头像「账号」弹窗（切换 / 删除 / 添加账号）。
- **多账号**：按 uid 去重，资料、课程缓存、SSO 凭据按账号隔离；点顶栏/侧栏头像可切号、退出。
- **课程**：原生课程列表（含「我教的课」）、章节树、视频播放 + 任务点上报、课程更多（成员 / 学习记录 / 资料 / 简介 / 考核）、作业 / 考试红点角标、课程任务（签到 / 分组任务动态列表）。课程详情页仿 APK 三 Tab：**任务**（作业 / 考试固定按钮 + 内嵌任务列表）、**章节**（内嵌章节树）、**更多**（固定资料入口 + 成员 / 学习记录 / 服务端更多导航 / 课程简介等）；顶栏菜单「在浏览器中打开课程首页」，无左侧课程卡片与通知按钮。
- **课程资料**：原生列表（文件夹下钻、目录内搜索、分页加载）；网页 / 笔记 / 微课等带 http(s) 地址的资料可在应用内直接打开，其余类型可一键转到网页版资料页。
- **课程任务**：原生列表（`ppt/activeAPI/taskactivelist`）；按服务端顺序展示签到、分组任务等动态项（标题 / 结束时间 / 官方图标 / 未读点）。点击行为对齐官方 `V8→H8→x8`：点开先写本地已读（`CourseTaskReads`，对应官方 `TaskRedCountDatabase`，只写本地）→ 消红点 → 用应用内网页壳打开服务端 `url`（签到复用定位 / 拍照 / 扫码桥）→ 返回后自动重拉列表。未读口径同官方 `M8`：仅「进行中且 `startTime` 在最近 7 天内」的任务按本地已读判断红点，其余一律已读。
- **懒加载与缓存**：课程页初始只请求「任务」Tab，切到「章节」/「更多」首次才创建页面并请求，已访问 Tab 用 KeepAlive 保持状态。服务层缓存：任务 60 秒内存；章节树 30 分钟 `AppStore` 持久缓存；更多 v2 导航与课程信息 10 分钟内存缓存；下拉 / 按钮 / 顶栏刷新强制重拉并更新缓存。
- **章节阅读「上一节 / 下一节」**：接住 H5 通知 `CLIENT_CHAPTER_CHANGE_PAGE`（`optionType` 1 上 / 2 下，`cardNum` 当前卡片下标）；`ChapterService.fetchCards` 调 `gas/knowledge` 取节内 `card.data[]`，`VideoService.cardsUri(..., num: 下标)` 加载对应卡片；节内先翻卡片，边界时跳到相邻可读节（跳过 layer=1 章标题；上一节落到最后一张卡片）；首末节提示；用 `pushReplacement` 换页，返回直接回章节列表。
- **网页加载进度**：Windows 后端 `LoadingState`（`none / loading / navigationCompleted`）经 `web_progress.dart` 映射为 0 / 0.15 / 1.0；Android 的真实百分比把 0.99 以上归一为完成；`navigationCompleted` 主文档可用后进度条即隐藏，不再卡在 15%。
- **考试 / 签到**：手机端进入考试 + 交卷；全类型签到（普通 / 签到码 / 手势 / 二维码 / 拍照 / 位置 / 位置 + 人脸）。
- **网页控制台**：内置 WebView 控制台承载所有 H5 页面，桥脚本常驻注入，另有可选用户脚本（如考试页解除粘贴限制）。
- **相机**：Android 实时扫码 + 系统相机；Windows 抓拍 + 纯 Dart 解码。
- **双端适配**：Android + Windows，窗口尺寸与位置持久化。

> 功能会随开发继续补齐，具体以代码为准。

## 声明（请先阅读）

> [!WARNING]
> **本项目仅供学习交流，请先阅读以下声明再使用：**
>
> - 本项目为第三方**非官方**客户端，与超星 / 学习通官方无关；
> - 只是证明**正向路线可行**，**不保证功能可用**，也不保证持续维护；
> - **禁止用于考试等敏感场景**，也请勿用于任何违反学校规定或法律法规的用途；
> - 使用本项目（含由它 fork 出的版本）所造成的一切后果，**由使用者自行承担**；
> - 推荐 **fork 后自行分析和开发**，请遵守开源协议（[GPLv3](LICENSE)）。

## 目录

```
lib/
├─ main.dart
├─ app/                        外壳：MaterialApp / 两 tab / 导航 / 顶栏入口（扫一扫 + 账号头像）
├─ core/                       纯能力层（不依赖 Flutter 页面）
│  ├─ net/                     cx_http / cx_client / cx_headers / cx_ua / http_cookies
│  ├─ api/                     各域接口（URL + 请求 + 解析）：course / chapter / video / course_info /
│  │                           course_detail / course_more / study_record / notice / native_login /
│  │                           qr_login / sso_client / version_watch / course_materials / work_exam_api / course_tasks
│  ├─ model/                   纯数据模型：course / chapter / video / user_profile / account_entry
│  ├─ auth/                    account（多账号会话）/ account_storage / cookie_codec / sso_bootstrap
│  ├─ sign/                    签到协议：sign_photo / sign_face / sign_location / sign_device_code
│  ├─ ua/                      ua_algorithm / pc_ua_algorithm / ua_presets（数据+规则）/ ua_types（枚举+UaPreset）/ cx_target
│  ├─ settings/                app_settings / host_config / app_store / app_paths / course_store / course_task_reads
│  ├─ platform/                native_channel / image_cache / local_env / aes128 / scan_content
│  └─ ui/                      通用组件：ui_kit / async_view / cx_image / user_avatar / screen_size_ext
├─ web/                        WebView 宿主抽象 + 平台实现（inappwebview / windows）+ page_advisor + exit_guard
├─ bridge/                     JSBridge 宿主侧
│  ├─ bridge_assets.dart / bridge_dispatcher.dart
│  └─ handlers/                按域注册 + CLIENT_* 通知处理（env / sign / user / host / notification / support）
├─ features/                   用户可见页面
│  ├─ console/                 内置网页控制台（web_console_page.dart + web_console/ 子件 + 收藏 / 历史 / 桥测试页）
│  ├─ course/                  课程列表 / 卡片 / 首页 / 章节 / 视频 / 更多 / 成员 / 学习记录 / 资料 / 任务
│  ├─ account/                 统一登录页（login_page + tabs/ 四面板）/ web_login_page /
│  │                           account_switcher_dialog（切换 / 删除 / 添加账号）/ cookie_login_dialog 薄壳
│  ├─ profile/                 「我的」
│  ├─ scan/                    相机扫码 / 拍照（Android + Windows）
│  ├─ sign/                    签到 UI 弹窗（位置库 / 扫码输入 / 照片来源）
│  └─ settings/                设置页 + 分组页 + widgets/*
├─ diag/                       诊断日志（bridge_log）
├─ inject/                     用户脚本开关（assets/inject/）
└─ debug/                      cx_control（ext.cxapp.*）+ VM Service beacon

assets/bridge/cx_bridge.js     注入脚本（桥对象 + 反检测 + webRequestSign + CLIENT_* 通知）
assets/inject/                 可选用户脚本（如 exam_unlock_paste.js）
test/                          按 lib/ 镜像分目录：core/ bridge/ features/ app/ web/ inject/
```

## 构建与运行

需要 Flutter 3.44+（Dart 3.12+）。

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
| --- | --- |
| `tag` | 发布 tag（如 `v1.0.0`）。有值 → 构建后发布到该 tag 的 GitHub Release；留空 → 仅测试打包，产物在本次运行页面下载 |
| `build_android` | 构建 Android APK（按 ABI 拆分：arm64-v8a / armeabi-v7a / x86_64） |
| `build_windows` | 构建 Windows 便携版 zip |

- 版本号：版本名取 `tag`（去掉 `v` 前缀；留空则读 `pubspec.yaml` 的 `version`）并追加 9 位 commit hash（如 `1.0.0-a1b2c3d4e`）；build 号为 git 提交总数。
- 产物：`study_app_android_<版本>_<abi>.apk`、`study_app_windows_<版本>_x64_portable.zip`；每次运行的 Job Summary/日志会列出文件大小与 SHA256。
- Android 正式签名（可选，仅 `tag` 非空时尝试）：在仓库 Secrets 配置 `SIGN_KEYSTORE_BASE64`（keystore 文件 base64）、`KEYSTORE_PASSWORD`、`KEY_ALIAS`、`KEY_PASSWORD`。未配置时回退 debug 签名（不同次构建证书不同，不能互相覆盖安装）。
- 本地需要正式签名时：把 keystore 放到 `android/app/key.jks`，并写 `android/key.properties`（`storeFile=key.jks`、`storePassword`、`keyAlias`、`keyPassword` 四项）；这两个文件已被 `.gitignore` 忽略。

## 调试

- debug 构建会在 VM Service 中注册 `ext.cxapp.*` 控制面扩展（切 tab / 开页面 / 读状态 / 改设置），release 下为空操作。
- debug 构建启动时会把 VM Service 地址写入 App 私有目录的 `cx_vm_service.txt`（地址 / pid / 时间戳），方便外部调试工具免 logcat 直接 attach。
- 桌面端 WebView2 开启本地调试端口 `9223`（仅绑定 `127.0.0.1`）；手机端 WebView 调试端口由外部工具通过 `adb forward` 转发。

## 工程约定

1. **一律 `package:` 绝对导入**（`always_use_package_imports`）。
2. **分层方向**：`app → features → core / web / bridge`；`core / web / bridge` 不反向引用 `features / app`。
3. **源自 APK 的能力固定手机 App UA**（`WebConsolePage.apk` / `CxHeaders.api()`），全局 UA 只服务网页行为。
4. **接口来源：APK 反编译优先**，HTML 解析只用于 H5 自带页面（如课程首页取 `enc/openc`）。
5. 测试数据使用 `9` 开头的合成号段，不包含真实账号信息。

## 已知限制

- UA 尾部标记必须由算法生成（`core/ua/ua_algorithm.dart`），不要手写；
- Windows 端 `CookieManager` 读写不稳定，cookie 一律走 WebView 宿主（存活宿主登记见 `web/active_web_hosts.dart`，按 host 的读写/清理由 `web/web_cookie_sync.dart` 统一处理）；
- 官方部分容器用腾讯 X5 内核，本宿主用系统 WebView，深度内核指纹可能露；
- 服务端侧（抓拍 / 人脸 / 心跳 / 交卷落库）不受宿主控制。

## 许可证

本项目采用 [GNU General Public License v3.0](LICENSE)（GPLv3）发布。
