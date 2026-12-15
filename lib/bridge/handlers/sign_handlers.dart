import 'dart:convert';
import 'dart:io';

import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/sign/sign_photo.dart';
import 'package:study_app/diag/bridge_log.dart';

void registerSignHandlers(BridgeDispatcher d) {
  // ---------- 签到：拍照上传（页面 CLIENT_CHOOSE_IMAGE → 宿主代传） ----------
  //
  // 页面在 WebView 里不能直接传 pan-yz（跨域，浏览器会拦），所以由 Dart 侧
  // 用本地照片走真实上传协议，再把 photoResult 回给页面：
  //   JS: invoke('host.sign.uploadPhoto') → {photoResult: "<JSON 串>"}
  d.register('host.sign.uploadPhoto',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    String path = '';
    if (ctx.pickSignPhoto != null) {
      path = (await ctx.pickSignPhoto!())?.trim() ?? '';
      // 用户取消：不要弹错误提示，让页面停在拍照页即可。
      if (path.isEmpty) {
        return const BridgeReply.ok(<String, Object?>{'cancelled': true});
      }
    }
    if (path.isEmpty) path = AppSettings.instance.signPhotoPath.trim();
    if (path.isEmpty) {
      return const BridgeReply.fail('没有选择签到照片');
    }
    final File file = File(path);
    if (!file.existsSync()) {
      return BridgeReply.fail('找不到签到照片：$path');
    }
    final String cid = ctx.config.cxcid;
    final String sc = ctx.config.cxSecret;
    if (cid.isEmpty || sc.isEmpty) {
      return const BridgeReply.fail('缺少签名凭据（cxcid/cxSecret），请先在 设置 → 账号 刷新');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > 8 * 1024 * 1024) {
      return const BridgeReply.fail('签到照片超过 8MB，请换一张');
    }
    final String filename = path.split(Platform.pathSeparator).last;
    ctx.toast('正在上传签到照片…');
    final Map<String, dynamic> json = await SignPhoto.upload(
      bytes: bytes,
      filename: filename,
      uid: Account.instance.uid,
      cookie: Account.instance.cookie,
      userAgent: ctx.config.userAgent,
    );
    final Object? objectId = json['objectId'];
    if (objectId is! String || objectId.isEmpty) {
      return BridgeReply.fail('上传返回异常：${json['msg'] ?? json}');
    }
    final Map<String, dynamic> data = json['data'] is Map
        ? Map<String, dynamic>.from(json['data'] as Map)
        : <String, dynamic>{};
    final int size = data['size'] is num ? (data['size'] as num).toInt() : bytes.length;
    final String name = '${data['name'] ?? filename}';
    final int resid = data['resid'] is num
        ? (data['resid'] as num).toInt()
        : int.tryParse('${data['resid'] ?? ''}') ?? 0;
    final ({int width, int height}) dim = SignPhoto.imageSize(bytes);
    final Map<String, Object?> photo = SignPhoto.buildPhotoResult(
      objectId: objectId,
      resid: resid,
      size: size,
      name: name,
      width: dim.width,
      height: dim.height,
      cid: cid,
      sc: sc,
    );
    ctx.log.add(
      LogKind.info,
      'sign.uploadPhoto',
      'objectId=$objectId size=$size ${dim.width}x${dim.height}',
    );
    ctx.toast('照片已上传，正在提交签到…');
    return BridgeReply.ok(<String, Object?>{'photoResult': jsonEncode(photo)});
  });

}
