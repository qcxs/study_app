part of 'notification_handlers.dart';

// 人脸 / 设备能力 / 章节视频 / 分段切换。

Future<BridgeReply?> _faceRecognitionBlink(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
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
}


Future<BridgeReply?> _limitKeyboard(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 考试页：页面 bind 后立刻 post，等 native 回 {result:1} 才认为「已在用学习通输入法」，
  // 否则弹「考试需选择使用学习通输入法」。桌面壳没有该输入法，按「已满足」应答。
  ctx.log.add(LogKind.info, 'notification:limitKeyboard', '已满足（回 result=1）');
  return const BridgeReply.ok(<String, Object?>{'result': 1});
}

Future<BridgeReply?> _screenMonitorStatus(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 考试页等 `{result:1,status:1}` 免得卡「请开启屏幕录制」；桌面壳没有屏录，
  // 按「已开启」应答（与官方回执同形）。
  ctx.log.add(LogKind.info, 'notification:screenMonitor', '已满足（回 result=1,status=1）');
  return const BridgeReply.ok(<String, Object?>{'result': 1, 'status': 1});
}

Future<BridgeReply?> _deviceFlag(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 官方 Lzu4：把设备唯一号 AES 后 base64 塞进 `flagInfo` 回推。
  // 我们按账号维度持久化的签到设备码（HostConfig.signDeviceCode）同形回。
  ctx.log.add(LogKind.info, 'notification:deviceFlag', 'flagInfo');
  return BridgeReply.ok(<String, Object?>{'flagInfo': ctx.config.signDeviceCode});
}

Future<BridgeReply?> _openChapterVideo(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 由页面级 onNotification 接管（VideoPage）；这里只记一条，便于确认桥通了。
  ctx.log.add(
    LogKind.info,
    'notification:chapterVideo',
    '${payload['objectId'] ?? payload['objectid'] ?? ''}',
  );
  return null;
}

Future<BridgeReply?> _segmentControl(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 页面要求顶栏画「作业 / 考试」这类分段切换（APK 里是 `WebTitleTabView`）。
  // 选中后要在页面里执行对应 option，所以只把数据交给宿主，由宿主渲染 + 回调。
  final Object? rawSegments = payload['segments'];
  final List<({String title, String option})> segments =
      <({String title, String option})>[
    if (rawSegments is List)
      for (final Object? raw in rawSegments)
        if (raw is Map && '${raw['title'] ?? ''}'.trim().isNotEmpty)
          (
            title: '${raw['title'] ?? ''}'.trim(),
            option: '${raw['option'] ?? ''}'.trim(),
          ),
  ];
  if (segments.isEmpty) return null;
  final Object? rawIndex = payload['defaultIndex'];
  final int index = rawIndex is int ? rawIndex : 0;
  ctx.log.add(
    LogKind.info,
    'notification:segment',
    '${segments.map((({String title, String option}) s) => s.title).join(' / ')}'
        '（默认 ${index.clamp(0, segments.length - 1)}）',
  );
  ctx.onSegmentControl?.call(segments, index);
  return null;
}
