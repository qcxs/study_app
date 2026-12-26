---
title: study_app · 学习通第三方客户端
description: study_app：用 Flutter 从零实现的学习通第三方客户端，支持 Android 与 Windows。正向自写方案、已实现功能、技术架构、构建运行与已知限制。
editLink: false
---

# study_app · 学习通第三方客户端

> 用 Flutter 从零实现的学习通（`com.chaoxing.mobile`）第三方客户端，支持 **Android** 与 **Windows**。

::: tip 官方地址
本项目是第三方**非官方**客户端，与超星 / 学习通官方无关。唯一官方仓库是 [qcxs/study_app](https://github.com/qcxs/study_app)，官方文档站为 https://qcxs.github.io/study_app/ 。遇到问题请以官方仓库的 issue 与提交记录为准。
:::

## 这是什么

study_app 不修改、不劫持官方 App，而是自己搭一个网页容器，把官方 H5 页面需要的运行环境按官方规则补齐，让页面像在官方 App 里一样工作：

- **网页容器**：Flutter 承载的 WebView 宿主（Android 使用系统 WebView，Windows 使用 WebView2），内置常驻的 JS 桥脚本；
- **运行环境**：UA、设备信息、JSBridge、`webRequestSign` 签名、Cookie / 会话 / SSO 凭据；
- **原生能力**：课程、章节、视频任务点、课程资料、课程任务、通知红点等直接走 JSON 接口，不依赖解析网页；
- **业务页面**：考试、签到、作业、更多内容等仍是官方 H5，由宿主补齐它们需要的桥接能力。

也就是说：**页面还是那些页面，但外壳、导航、账号体系与原生功能都由自己掌握。**

## 文档怎么读

| 你的目的 | 建议顺序 |
|---|---|
| 想了解为什么自己做客户端 | [正向方案：自己写一个客户端](/forward) → [功能总览](/features) |
| 想看现在能做什么 | [功能总览](/features) |
| 想读懂代码结构 | [技术架构](/architecture) → [登录与多账号](/account) → [课程与学习](/courses) |
| 想跑起来 / 自己打包 | [构建与运行](/build) |
| 遇到问题 / 想看边界 | [常见问题与已知限制](/faq) |

## 相关项目

- **逆向与原理**：[超星学习通修改教程](https://qcxs.github.io/chaoxing/)（脱壳、重打包、UA / 签名 / 桥协议等原理拆解）
- **不改包的另一种路线**：[StudyHooks：学习通 LSPosed 模块](https://qcxs.github.io/study_hooks/)（不重打包，运行时 hook 官方 App）
- **客户端源码**：[qcxs/study_app](https://github.com/qcxs/study_app)

## 声明（请先阅读）

::: warning 仅供学习交流
- 本项目为第三方**非官方**客户端，与超星 / 学习通官方无关；
- 只是证明**正向路线可行**，**不保证功能可用**，也不保证持续维护；
- **禁止用于考试等敏感场景**，也请勿用于任何违反学校规定或法律法规的用途；
- 使用本项目（含由它 fork 出的版本）所造成的一切后果，**由使用者自行承担**；
- 推荐 **fork 后自行分析和开发**，请遵守开源协议（[GPLv3](https://github.com/qcxs/study_app/blob/main/LICENSE)）。
:::

## 许可证

本项目采用 [GNU General Public License v3.0](https://github.com/qcxs/study_app/blob/main/LICENSE)（GPLv3）发布。
