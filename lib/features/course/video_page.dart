import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:study_app/core/api/chapter_api.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/net/cx_http.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/core/api/video_api.dart';
import 'package:study_app/web/web_host.dart';

/// 章节视频播放页（自建客户端版）。
///
/// 为什么用 WebView + HTML5 `<video>`：
///   * APK 用的是 ijkplayer + 自绘控制条，复刻成本高、Windows 端也没有对应内核；
///   * 学习通的视频本身就是签名过的 mp4 直链（`s2.cldisk.com/.../sd.mp4?at_&ak_&ad_`），
///     HTML5 能播；
///   * 真正要复刻的是**任务点心跳**（`multimedia/log`），那部分完全在 Dart 侧按
///     dex 里的算法实现（见 [VideoService.reportEnc]），与播放器内核无关。
class VideoPage extends StatefulWidget {
  const VideoPage({
    super.key,
    required this.item,
    required this.chapter,
    required this.attachment,
    this.bridge,
  });

  final CourseItem item;
  final ChapterNode chapter;
  final ChapterAttachment attachment;

  /// 由 H5 的 `CLIENT_OPEN_CHAPTER_VIDEO` 直接带进来的参数（有就不联网取流）。
  final VideoBridgeParam? bridge;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> {
  late final WebHost _host;

  VideoPageConfig _config = VideoPageConfig.empty;
  VideoAttachmentConfig? _att;
  VideoStatus _status = VideoStatus.empty;

  bool _loading = true;
  String? _error;
  bool _hostLoaded = false;

  // 播放状态（由 HTML5 video 事件回传）
  bool _playing = false;
  double _now = 0;
  double _duration = 0;
  bool _started = false;

  // 上报状态
  bool? _passed;
  String _reportNote = '';
  int _lastBeatSec = -1;
  bool _reporting = false;
  Timer? _ticker;

  double _speed = 1;

  @override
  void initState() {
    super.initState();
    _host = createWebHost(
      onMessage: _onJsMessage,
      onUrl: (_) {},
      onProgress: (_) {},
      onError: (String e) {
        if (!mounted) return;
        setState(() => _error = 'WebView：$e');
      },
      onScheme: (_) {},
    );
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    _load();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_host.dispose());
    super.dispose();
  }

  // ---------------------------------------------------------------- 数据

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _hostLoaded = false;
    });
    // 来自 H5 桥：直链/时长/otherInfo 都已算好，但 `duration` 可能是**任务点上限**
    // 而不是视频真实时长，拿它上报会被服务端 403；
    // `reportUrl` / `dtoken` 也要以配置/status 为准。所以这里始终补一次，
    // 补失败才退回桥参数（不影响播放）。
    final VideoBridgeParam? b = widget.bridge;
    if (b != null && b.ok) {
      final String objectId =
          b.objectId.isEmpty ? widget.attachment.objectId : b.objectId;
      final VideoPageConfig fetched =
          await VideoService.fetchPageConfig(widget.item, widget.chapter.id);
      final VideoStatus fs = fetched.ok
          ? await VideoService.fetchStatus(objectId, k: fetched.fid)
          : VideoStatus.empty;
      if (!mounted) return;
      final VideoPageConfig cfg = VideoPageConfig(
        reportUrl:
            fetched.reportUrl.isNotEmpty ? fetched.reportUrl : b.reportUrl,
        reportTimeInterval:
            fetched.ok ? fetched.reportTimeInterval : b.reportTimeInterval,
        courseId: b.courseId.isNotEmpty ? b.courseId : fetched.courseId,
        clazzId: b.clazzId.isNotEmpty ? b.clazzId : fetched.clazzId,
        knowledgeId: fetched.knowledgeId,
        cpi: fetched.cpi,
        fid: fetched.fid,
        state: fetched.state,
        isFiled: fetched.isFiled,
        mtEnc: fetched.mtEnc,
        attachments: fetched.attachments,
        error: fetched.error,
      );
      final VideoStatus st = VideoStatus(
        http: b.http.isNotEmpty ? b.http : fs.http,
        duration: fs.duration > 0 ? fs.duration : b.duration,
        dtoken: fs.dtoken,
        length: fs.length,
        filename: fs.filename,
        screenshot: fs.screenshot,
        status: fs.status.isNotEmpty ? fs.status : 'success',
        httpLines: fs.httpLines,
        error: (b.http.isNotEmpty || fs.http.isNotEmpty) ? null : fs.error,
      );
      final VideoAttachmentConfig? base = cfg.attachmentOf(objectId);
      final VideoAttachmentConfig att = VideoAttachmentConfig(
        objectId: objectId,
        jobId: b.jobId.isNotEmpty ? b.jobId : (base?.jobId ?? ''),
        otherInfo: b.otherInfo.isNotEmpty ? b.otherInfo : (base?.otherInfo ?? ''),
        aid: base?.aid ?? '',
        mid: base?.mid ?? '',
        begins: b.begins > 0 ? b.begins : (base?.begins ?? 0),
        ends: b.ends > 0 ? b.ends : (base?.ends ?? 0),
        type: 'video',
        module: base?.module ?? 'insertvideo',
      );
      setState(() {
        _config = cfg;
        _att = att;
        _status = st;
        _duration = st.duration.toDouble();
        _loading = false;
        _error = st.http.isEmpty ? (st.error ?? '没有视频直链') : null;
      });
      if (st.http.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _loadHtml());
      }
      return;
    }
    final VideoPageConfig cfg =
        await VideoService.fetchPageConfig(widget.item, widget.chapter.id);
    // `k` 用页面下发的 fid（即 `?k=<fid>&flag=normal&ro=0`）。
    final VideoStatus st = await VideoService.fetchStatus(
      widget.attachment.objectId,
      k: cfg.fid,
    );
    if (!mounted) return;
    setState(() {
      _config = cfg;
      _status = st;
      _att = cfg.attachmentOf(widget.attachment.objectId);
      _duration = st.duration.toDouble();
      _loading = false;
      _error = cfg.error ?? st.error;
    });
    if (cfg.ok && st.ok) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadHtml());
    }
  }

  Future<void> _loadHtml() async {
    if (_hostLoaded || _status.http.isEmpty) return;
    _hostLoaded = true;
    final String url = _status.http
        .replaceAll('&', '&amp;')
        .replaceAll('"', '%22');
    final String html = '''
<!doctype html><html><head>
<meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
<style>
 html,body{margin:0;padding:0;height:100%;background:#000;overflow:hidden}
 video{width:100%;height:100%;object-fit:contain;background:#000}
</style></head><body>
<video id="v" src="$url" playsinline controls preload="metadata"></video>
<script>
(function(){
  var v=document.getElementById('v');
  var last=0;
  function put(o){ try{ window.flutter_inappwebview.callHandler('cxBridge', JSON.stringify(o)); }catch(e){} }
  v.addEventListener('loadedmetadata',function(){ put({ev:'meta',d:v.duration||0}); });
  v.addEventListener('play',function(){ put({ev:'play',t:v.currentTime||0,d:v.duration||0}); });
  v.addEventListener('pause',function(){ if(!v.ended){ put({ev:'pause',t:v.currentTime||0,d:v.duration||0}); } });
  v.addEventListener('seeking',function(){ last=v.currentTime||0; });
  v.addEventListener('seeked',function(){ put({ev:'seek',from:last,to:v.currentTime||0,d:v.duration||0}); });
  v.addEventListener('timeupdate',function(){ put({ev:'time',t:v.currentTime||0,d:v.duration||0}); });
  v.addEventListener('ended',function(){ put({ev:'ended',t:v.currentTime||0,d:v.duration||0}); });
  v.addEventListener('error',function(){ put({ev:'error',code:(v.error&&v.error.code)||0}); });
  window.cxPlay=function(){ v.play(); };
  window.cxPause=function(){ v.pause(); };
  window.cxRate=function(r){ v.playbackRate=r; };
  put({ev:'ready'});
})();
</script></body></html>
''';
    // 页面源必须是 mooc1-api：CDN 会拒绝 cx.local 这类陌生源（直链 403），
    // 用官方源后 `<video>` 才能拿到 206/video/mp4。
    await _host.loadHtml(html, baseUrl: 'https://mooc1-api.chaoxing.com/');
  }

  // ------------------------------------------------------------- JS 事件

  void _onJsMessage(String raw) {
    Map<String, Object?>? m;
    try {
      final Object? v = jsonDecode(raw);
      if (v is Map) m = v.cast<String, Object?>();
    } catch (_) {
      return;
    }
    if (m == null || !mounted) return;
    final String ev = CxHttp.str(m['ev']);
    final double t = _num(m['t']);
    final double d = _num(m['d']);
    switch (ev) {
      case 'meta':
      case 'time':
        setState(() {
          if (d > 0) _duration = d;
          _now = t;
        });
        break;
      case 'play':
        setState(() {
          _playing = true;
          if (d > 0) _duration = d;
          _now = t;
        });
        if (!_started) {
          _started = true;
          _report(VideoReportType.start, progress: t.toInt());
        }
        break;
      case 'pause':
        setState(() {
          _playing = false;
          _now = t;
        });
        _report(VideoReportType.pause, progress: t.toInt());
        break;
      case 'seek':
        final double from = _num(m['from']);
        final double to = _num(m['to']);
        setState(() {
          _now = to;
          if (d > 0) _duration = d;
        });
        _report(
          VideoReportType.drag,
          progress: to.toInt(),
          playingText: '${from.toInt()}-${to.toInt()}',
        );
        break;
      case 'ended':
        setState(() {
          _playing = false;
          _now = t;
        });
        _report(VideoReportType.complete, progress: t.toInt());
        break;
      case 'error':
        setState(() => _error = '视频加载失败（code=${m!['code']}）');
        break;
    }
  }

  double _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  // --------------------------------------------------------------- 上报

  /// 上报用的整数时长：**以 `ananas/status` 为准**。
  ///
  /// `<video>` 的 `duration` 是浮点（如 2887.54），四舍五入成 2888 与服务端
  /// 下发的 2887 不一致时，`multimedia/log` 会直接 403。
  int get _reportDuration =>
      _status.duration > 0 ? _status.duration : _duration.round();

  /// `clipTime`：视频有节选时用 `vbegin_vend`，否则 `0_<duration>`。
  String _clipTime() {
    final int begins = _att?.begins ?? 0;
    final int ends = _att?.ends ?? 0;
    if (begins >= 0 && ends > 0) return '${begins}_$ends';
    return '0_$_reportDuration';
  }

  Future<void> _report(
    VideoReportType type, {
    required int progress,
    String? playingText,
  }) async {
    final VideoAttachmentConfig? att = _att;
    if (att == null || _reporting) return;
    if (!_config.ok || _config.reportUrl.isEmpty) {
      setState(() => _reportNote = '不上报：${_config.error ?? '没有 reportUrl'}');
      return;
    }
    if (_config.isReview) {
      setState(() => _reportNote = '复习模式：不上报');
      return;
    }
    _reporting = true;
    final VideoReportResult r = await VideoService.report(
      config: _config,
      attachment: att,
      objectId: widget.attachment.objectId,
      progressSec: progress,
      duration: _reportDuration,
      clipTime: _clipTime(),
      type: type,
      playingTimeText: playingText,
      dtoken: _status.dtoken,
    );
    _reporting = false;
    if (!mounted) return;
    setState(() {
      if (r.error != null) {
        _reportNote = '上报失败：${r.error}';
      } else {
        final String name = _typeName(type);
        _reportNote = '已上报 $name（${progress}s）'
            '${r.isPassed == null ? '' : (r.isPassed! ? ' · 任务点已通过' : '')}';
        if (r.isPassed != null) _passed = r.isPassed;
        if (type == VideoReportType.playing) _lastBeatSec = progress;
      }
    });
  }

  String _typeName(VideoReportType t) {
    switch (t) {
      case VideoReportType.playing:
        return '心跳';
      case VideoReportType.drag:
        return '拖动';
      case VideoReportType.pause:
        return '暂停';
      case VideoReportType.start:
        return '开始';
      case VideoReportType.complete:
        return '完成';
    }
  }

  /// 心跳：按服务端 `reportTimeInterval`（默认 60s）发一次 `playing`。
  void _onTick() {
    if (!mounted || !_playing) return;
    setState(() {}); // 只刷新底栏时间
    final int interval = _config.reportTimeInterval <= 0
        ? 60
        : _config.reportTimeInterval;
    final int sec = _now.round();
    if (sec - _lastBeatSec >= interval) {
      _lastBeatSec = sec;
      _report(VideoReportType.playing, progress: sec);
    }
  }

  // ---------------------------------------------------------------- UI

  void _setSpeed(double v) {
    setState(() => _speed = v);
    _host.runJs('window.cxRate ? cxRate($v) : null;');
  }

  @override
  Widget build(BuildContext context) {
    final String title = widget.chapter.label.isEmpty
        ? widget.chapter.name
        : '${widget.chapter.label}  ${widget.chapter.name}';
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          PopupMenuButton<double>(
            tooltip: '倍速',
            initialValue: _speed,
            onSelected: _setSpeed,
            itemBuilder: (_) => const <PopupMenuEntry<double>>[
              PopupMenuItem<double>(value: 1.0, child: Text('1.0x')),
              PopupMenuItem<double>(value: 1.25, child: Text('1.25x')),
              PopupMenuItem<double>(value: 1.5, child: Text('1.5x')),
              PopupMenuItem<double>(value: 2.0, child: Text('2.0x')),
            ],
            icon: const Icon(Icons.speed),
          ),
          IconButton(
            tooltip: '重新加载',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(child: _buildPlayer(context)),
          _buildStatusBar(context),
        ],
      ),
    );
  }

  Widget _buildPlayer(BuildContext context) {
    if (!webHostSupported) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: InfoBanner(
            icon: Icons.tv_off_outlined,
            title: '当前平台没有 WebView 后端',
            text: '视频页依赖 WebView 播放 mp4；Windows / Android 才可用。',
          ),
        ),
      );
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && !_status.ok) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              InfoBanner(
                icon: Icons.cloud_off,
                title: '视频没打开',
                text: '$_error',
              ),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    return Stack(
      children: <Widget>[
        _host.buildView(context),
        if (!_playing)
          Center(
            child: FloatingActionButton.large(
              backgroundColor: Colors.black54,
              onPressed: () => _host.runJs('window.cxPlay ? cxPlay() : null;'),
              child: const Icon(Icons.play_arrow, size: 44, color: Colors.white),
            ),
          ),
      ],
    );
  }

  Widget _buildStatusBar(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool review = _config.isReview;
    final String state = review
        ? '复习模式（不上报）'
        : (_config.reportUrl.isEmpty ? '无 reportUrl（不上报）' : '任务点上报中');
    final String time = '${_fmt(_now)} / ${_fmt(_duration <= 0 ? _status.duration.toDouble() : _duration)}';
    return Material(
      color: cs.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    _passed == true ? Icons.task_alt : Icons.timelapse,
                    size: 16,
                    color: _passed == true ? cs.primary : cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$_stateText  ·  $state  ·  $time',
                      style: TextStyle(fontSize: 12, color: cs.onSurface),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                _reportNote.isEmpty ? '等待播放…' : _reportNote,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _stateText {
    if (_passed == true) return '任务点已通过';
    if (_passed == false) return '任务点未通过';
    return '任务点未知';
  }

  String _fmt(double sec) {
    final int s = sec.isFinite ? sec.round() : 0;
    final int m = s ~/ 60;
    final int r = s % 60;
    return '$m:${r.toString().padLeft(2, '0')}';
  }
}
