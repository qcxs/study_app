import 'package:flutter/foundation.dart';

/// 章节视频：取流 + 进度上报。
///
/// 三条链路：
/// ```
/// # 1) 视频元数据 / 直链（H5 视频页也用这个）
/// GET mooc1-api.chaoxing.com/ananas/status/<objectid>?k=<fid>&flag=normal&ro=0
///   → {"status":"success","duration":2887,"dtoken":"f16a…","http":"https://s2.cldisk.com/…"}
///
/// # 2) 视频页配置（reportUrl / reportTimeInterval / 每个附件的 jobid、otherInfo）
/// GET mooc1-api.chaoxing.com/knowledge/cards?clazzid&courseid&knowledgeid&cpi&…
///   → HTML 里 `mArg = {...}` 的 JSON
///
/// # 3) 进度上报
/// GET <reportUrl>/<dtoken>?otherInfo&courseId&playingTime&duration&akid=null
///     &jobid&clipTime&clazzId&objectId&userid&isdrag&enc&rt&dtype=Video&view=json
///   enc = md5("[clazzId][puid][jobid][objectId][playingTime秒*1000]"
///             "[d_yHJ!$pdA~5][duration秒*1000][clipTime]")
/// ```
@immutable
class VideoStatus {
  const VideoStatus({
    this.http = '',
    this.duration = 0,
    this.dtoken = '',
    this.length = 0,
    this.filename = '',
    this.screenshot = '',
    this.status = '',
    this.httpLines = const <String>[],
    this.error,
  });

  /// 主播放地址（带 `at_/ak_/ad_` 签名，用一次就过期前一直有效）。
  final String http;

  /// 时长（秒）。
  final int duration;

  /// 上报地址后缀（`<reportUrl>/<dtoken>`）。
  final String dtoken;

  /// 文件大小（字节）。
  final int length;

  final String filename;
  final String screenshot;

  /// `success` 才是正常返回。
  final String status;

  /// 多线路（`httpmd`）；[http] 为空时取第一条。
  final List<String> httpLines;

  final String? error;

  bool get ok => error == null && http.isNotEmpty;

  static const VideoStatus empty = VideoStatus();
}

/// 视频页 `mArg` 里的一条附件（视频）。
@immutable
class VideoAttachmentConfig {
  const VideoAttachmentConfig({
    required this.objectId,
    this.jobId = '',
    this.otherInfo = '',
    this.aid = '',
    this.mid = '',
    this.begins = 0,
    this.ends = 0,
    this.type = '',
    this.module = '',
  });

  final String objectId;

  /// 任务点 id（`jobid`）。
  final String jobId;

  /// 上报参数里的 `otherInfo`（形如 `nodeId_<knowledge>-cpi_<cpi>`，
  /// 服务端有时会在后面直接拼 `-rt_…-enc_…&courseId=…`，解析时已拆掉）。
  final String otherInfo;

  final String aid;
  final String mid;

  /// 视频节选起点 / 终点（秒，0 表示整段）。
  final int begins;
  final int ends;

  /// 附件类型（`video` / `document` …）。
  final String type;

  /// `property.module`（视频是 `insertvideo`）。
  final String module;

  bool get isVideo => type == 'video' || module == 'insertvideo';
}

/// 视频页配置（`knowledge/cards` 里 `mArg` 的 `defaults` + `attachments`）。
@immutable
class VideoPageConfig {
  const VideoPageConfig({
    this.reportUrl = '',
    this.reportTimeInterval = 60,
    this.courseId = '',
    this.clazzId = '',
    this.knowledgeId = '',
    this.cpi = '',
    this.fid = '',
    this.state = 0,
    this.isFiled = 0,
    this.mtEnc = '',
    this.attachments = const <VideoAttachmentConfig>[],
    this.error,
  });

  /// 上报基础地址（服务器下发），例：
  /// `https://mooc1-api.chaoxing.com/mooc-ans/multimedia/log/a/388903654`。
  final String reportUrl;

  /// 上报间隔（**秒**；服务端字段，客户端按毫秒用）。
  final int reportTimeInterval;

  final String courseId;
  final String clazzId;
  final String knowledgeId;
  final String cpi;
  final String fid;

  /// 1 = 已归档 / 已完成（复习模式，不再上报）。
  final int state;
  final int isFiled;

  /// 学习监控日志签名。
  final String mtEnc;

  final List<VideoAttachmentConfig> attachments;

  final String? error;

  bool get ok => error == null;

  /// 复习 / 归档模式：视频页本来就不上报。
  bool get isReview => state == 1 || isFiled == 1;

  VideoAttachmentConfig? attachmentOf(String objectId) {
    for (final VideoAttachmentConfig a in attachments) {
      if (a.objectId == objectId) return a;
    }
    return videos.isEmpty ? null : videos.first;
  }

  /// 只保留视频附件（`mArg.attachments` 里混着 pptx / pdf 等）。
  List<VideoAttachmentConfig> get videos =>
      attachments.where((VideoAttachmentConfig a) => a.isVideo).toList();

  VideoAttachmentConfig? get firstVideo {
    for (final VideoAttachmentConfig a in attachments) {
      if (a.isVideo) return a;
    }
    return null;
  }

  static const VideoPageConfig empty = VideoPageConfig();
}

/// 上报事件类型 —— 数值就是 URL 里的 `isdrag`（dex: `CommiteProgressType`）。
enum VideoReportType {
  playing(0),
  drag(1),
  pause(2),
  start(3),
  complete(4);

  const VideoReportType(this.code);

  final int code;
}

/// 上报结果。
@immutable
class VideoReportResult {
  const VideoReportResult({this.isPassed, this.error});

  /// 服务端返回任务点是否已通过（`{"isPassed":false}`）。
  final bool? isPassed;

  final String? error;

  bool get ok => error == null;
}
