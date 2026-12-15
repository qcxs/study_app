import 'dart:io';

import 'package:flutter/services.dart';

import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/handlers/bridge_support.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/sign/sign_face.dart';
import 'package:study_app/core/sign/sign_photo.dart';
import 'package:study_app/diag/bridge_log.dart';

/// 处理一条官方 `CLIENT_*` 通知（两条桥入口共用）。
Future<BridgeReply> handleClientNotification(
  String name,
  Object? userInfo,
  BridgeContext ctx,
) async {
  final String label = 'notification $name';
  ctx.log.add(
    LogKind.request,
    label,
    userInfo is String ? userInfo : '$userInfo',
  );

  // 官方 CLIENT_* 通知里会真正影响宿主行为的几个，按语义处理（其余仅记录）。
  final Map<String, Object?> payload = decodeUserInfo(userInfo);
  // 页面级旁路：章节页用它接 CLIENT_OPEN_CHAPTER_VIDEO（视频 / PPT 等）。
  ctx.onNotification?.call(name, payload);
  switch (name) {
    case 'CLIENT_OPEN_URL':
      final Object? url = payload['webUrl'] ?? payload['url'];
      // 课程首页（widget-course）这类 H5 给的是协议相对地址
      // （`//mooc1.chaoxing.com/work/task-list?…`，见 `openTeaWork()`），
      // 必须先补协议，否则会被当成无效链接静默丢弃 —— 表现就是「点了没反应」。
      final String target = absoluteUrl(url);
      if (isWebUrl(target)) {
        // 官方语义是「native 再开一个 WebView 容器」（带 title/toolbar 参数），
        // 所以优先压新页面；没有新页面能力（测试桩）时退回原地跳转。
        final void Function(String, String)? open = ctx.openPage;
        if (open != null) {
          final Object? title = payload['title'];
          open(target, title is String ? title : '');
        } else {
          ctx.openUrl(target);
        }
        ctx.log.add(LogKind.info, 'notification:openUrl', target);
      } else {
        ctx.log.add(LogKind.warn, 'notification:openUrl', '忽略无效链接 ${url ?? ''}');
      }
      break;
    case 'CLIENT_EXIT_LEVEL':
      // 页面要求退出一层容器（native 侧 pop 一个 WebView）
      ctx.log.add(LogKind.warn, 'notification:exitLevel', '${payload['level'] ?? 1}');
      ctx.exitHost();
      break;
    case 'CLIENT_WEB_EXTRAINFO':
      ctx.log.add(LogKind.info, 'notification:extraInfo', '${payload['typeflag'] ?? ''}');
      break;
    case 'CLIENT_DISPLAY_MESSAGE':
      // 页面用它弹原生 toast（签到成功 / 失败原因 / 验证码提示都走这条）。
      final String message = '${payload['message'] ?? ''}'.trim();
      if (message.isNotEmpty) {
        ctx.toast(message);
        ctx.log.add(LogKind.info, 'notification:displayMessage', message);
      }
      break;
    case 'CLIENT_USER_LOCATION':
      // 位置签到：页面等宿主回 {result:1, longitude, latitude, address}。
      // 返回的数据会被 web_console 用 __CX_SHELL_TRIGGER 推回页面。
      final Map<String, Object?>? loc = await ctx.pickSignLocation?.call();
      if (loc == null) {
        ctx.toast('已取消位置选择');
        return const BridgeReply.ok(<String, Object?>{'result': 0});
      }
      ctx.log.add(
        LogKind.info,
        'notification:userLocation',
        '${loc['latitude']},${loc['longitude']} ${loc['address'] ?? ''}',
      );
      return BridgeReply.ok(loc);
    case 'CLIENT_FACE_RECOGNITION_BLINK':
      // 人脸签到：页面请求 funTag=3（定位后采集人脸）。用「选择照片」代替相机，
      // 上传后按协议公式签 faceResult，页面会自己调 check-face-result 换 enc。
      final int funTag = int.tryParse('${payload['funTag'] ?? ''}') ?? 0;
      if (funTag != 3) {
        return const BridgeReply.ok(<String, Object?>{'result': 0});
      }
      final String? picked = await ctx.pickFacePhoto?.call();
      if (picked == null || picked.trim().isEmpty) {
        ctx.toast('已取消人脸照片');
        return const BridgeReply.ok(<String, Object?>{'result': 0});
      }
      final File file = File(picked);
      if (!file.existsSync()) {
        return BridgeReply.fail('找不到人脸照片：$picked');
      }
      final String cid = ctx.config.cxcid;
      final String sc = ctx.config.cxSecret;
      if (cid.isEmpty || sc.isEmpty) {
        return const BridgeReply.fail('缺少签名凭据，请先在 设置 → 账号 刷新');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 8 * 1024 * 1024) {
        return const BridgeReply.fail('人脸照片超过 8MB');
      }
      ctx.toast('正在上传人脸照片…');
      final Map<String, dynamic> json = await SignPhoto.upload(
        bytes: bytes,
        filename: picked.split(Platform.pathSeparator).last,
        uid: Account.instance.uid,
        cookie: Account.instance.cookie,
        userAgent: ctx.config.userAgent,
        fromMobilelearn: false,
      );
      final Object? objectId = json['objectId'];
      if (objectId is! String || objectId.isEmpty) {
        return BridgeReply.fail('人脸照片上传失败：${json['msg'] ?? json}');
      }
      final Map<String, Object?> face = SignFace.buildFaceResult(
        currentFaceId: objectId,
        cid: cid,
        sc: sc,
      );
      ctx.log.add(LogKind.info, 'sign.face', 'currentFaceId=$objectId');
      ctx.toast('人脸照片已上传');
      return BridgeReply.ok(face);
    case 'CLIENT_USER_INFO':
    case 'CLIENT_GET_USER_INFO':
      // 单向通知：页面靠 trigger 回调取数据；这里记一条便于与 user.info 对照
      ctx.log.add(LogKind.info, 'notification:userInfo', '${userPayload()}');
      break;
    case 'CLIENT_GET_LAST_USER_LOGINRES':
      // PC 登录页（`pcxxtpage=2`）用它显示「本机上次账号」。
      // 我们打开的是**无状态**登录页（clearCookiesOnStart），没有可回的本机账号；
      // 回 `{ok:true}` 会被页面当成"空账号" → 它 `reScan()` 切回账号表单，
      // 于是桌面 UA 下就看不到默认的二维码。这里静默不回，保持官方客户端的扫码形态。
      ctx.log.add(LogKind.info, 'notification:lastUserLoginRes', '未实现，保持扫码形态');
      return const BridgeReply.silent();
    case 'CLIENT_SET_CLIPBOARD':
    case 'CLIENT_COPY_TEXT':
      final Object? text =
          payload['text'] ?? payload['content'] ?? payload['value'];
      if (text != null) {
        await Clipboard.setData(ClipboardData(text: '$text'));
        ctx.log.add(LogKind.info, 'notification:clipboard', '${'$text'.length} 字符');
      }
      break;
    case 'CLIENT_QRCODE_SCAN':
    case 'CLIENT_SCAN':
      // 页面自己发起的通用扫码：宿主不弹窗，只记一条便于排查
      ctx.log.add(
        LogKind.warn,
        'notification:scan',
        '通用扫码事件未接相机；请用签到页的 CLIENT_BARCODE_SCANNER 或手动粘贴内容',
      );
      break;
    case 'CLIENT_BARCODE_SCANNER':
      // 二维码签到：页面 `qiandao()` 调起宿主「扫一扫」，等 `{message, cancelFlag}`
      // 回包后自己走 `sacn_callback`（校验 aid == #activeId 才提交 stuSignajax）。
      // 手机端实时扫码；Windows 端抓拍一张离线解码；两条路都保留「粘贴二维码内容」。
      final String? scanText = await ctx.readScanCode?.call();
      if (scanText == null || scanText.trim().isEmpty) {
        ctx.log.add(LogKind.info, 'notification:scan', '用户取消扫码');
        return const BridgeReply.ok(<String, Object?>{'cancelFlag': 1});
      }
      ctx.log.add(
        LogKind.info,
        'notification:scan',
        '扫码内容 ${scanText.length} 字符',
      );
      return BridgeReply.ok(
        <String, Object?>{'message': scanText, 'cancelFlag': 0},
      );
    case 'CLIENT_DOWNLOAD':
    case 'CLIENT_OPEN_APP':
      ctx.log.add(
        LogKind.warn,
        'notification:$name',
        '桌面宿主不处理：${payload['url'] ?? payload['pkg'] ?? ''}',
      );
      break;
    case 'CLIENT_THIRD_LOGIN':
      // 安全验证页（tocheckmessage）验证通过后的原生回调。
      // 此时 cookie 已经在 WebView 里，但页面不会自己跳转；必须由宿主读回并收尾。
      final String loginUrl = '${payload['loginUrl'] ?? ''}';
      ctx.log.add(
        LogKind.info,
        'notification:thirdLogin',
        loginUrl.isEmpty ? '无 loginUrl' : 'loginUrl ${loginUrl.length} 字符',
      );
      final String cookie = await Account.instance.captureFromWebView();
      if (cookie.isEmpty) {
        ctx.log.add(LogKind.warn, 'notification:thirdLogin', '没读到 cookie');
        break;
      }
      final SsoBootstrapResult sso = await refreshSsoCredential();
      ctx.log.add(
        LogKind.info,
        'notification:thirdLogin',
        '已保存登录态；${sso.message}',
      );
      await ctx.onLoginComplete?.call();
      break;
    case 'CLIENT_LIMIT_KEYBOARD':
      // 考试页：页面 bind 后立刻 post，等 native 回 {result:1} 才认为「已在用学习通输入法」，
      // 否则弹「考试需选择使用学习通输入法」。桌面壳没有该输入法，按「已满足」应答。
      // 注意：这里的回执会被宿主再 trigger 回页面（web_console_page._onHostMessage），
      // 若回 {accepted:true} 会让页面判为未切换 → 弹窗闪一下（切题时复现）。
      ctx.log.add(LogKind.info, 'notification:limitKeyboard', '已满足（回 result=1）');
      return const BridgeReply.ok(<String, Object?>{'result': 1});
    case 'CLIENT_OPEN_CHAPTER_VIDEO':
      // 由页面级 onNotification 接管（VideoPage）；这里只记一条，便于确认桥通了。
      ctx.log.add(
        LogKind.info,
        'notification:chapterVideo',
        '${payload['objectId'] ?? payload['objectid'] ?? ''}',
      );
      break;
    case 'CLIENT_SEGMENT_CONTROL':
      // 页面要求顶栏画「作业 / 考试」这类分段切换（APK 里是 `WebTitleTabView`）。
      // 选中后要在页面里执行对应 option，所以只把数据交给宿主，由宿主渲染 + 回调。
      final Object? rawSegments = payload['segments'];
      final List<({String title, String option})> segments =
          <({String title, String option})>[
        if (rawSegments is List)
          for (final Object? raw in rawSegments)
            if (raw is Map && '${raw['title'] ?? ''}'.trim().isNotEmpty)
              (
                title: '${raw['title']}'.trim(),
                option: '${raw['option'] ?? ''}'.trim(),
              ),
      ];
      if (segments.isEmpty) break;
      final Object? rawIndex = payload['defaultIndex'];
      final int index = rawIndex is int ? rawIndex : 0;
      ctx.log.add(
        LogKind.info,
        'notification:segment',
        '${segments.map((({String title, String option}) s) => s.title).join(' / ')}'
            '（默认 ${index.clamp(0, segments.length - 1)}）',
      );
      ctx.onSegmentControl?.call(segments, index);
      break;
    default:
      break;
  }
  return const BridgeReply.ok(<String, Object?>{'accepted': true});
}

