/// 内置**桥测试页**：从收藏夹进入，用来验证「宿主注入的 JS 桥到底好不好用」。
///
/// 为什么放 App 里而不是起 HTTP 服务：单独起服务要额外进程/端口，
/// 而 `loadData` 直接把 HTML 塞进 WebView —— 页面里能调到的桥与真实网站完全一样
/// （`cx_bridge.js` 是文档开始前注入的），验证结果最可信。
///
/// 页面能做：
///   * 列出所有桥对象/方法是否存在；
///   * 逐个调用 `__CX_SHELL__.invoke(...)`（user.info / env.device / host.cookie.count…）；
///   * 调官方形态的 `androidjsbridge.postNotification` / `jsBridge.postNotification`；
///   * 验签名复刻：`__CX_SHELL_SIGN__`（RSA-1024/SHA256）与 `__CX_SHELL_MD5__`、
///     `__CX_SHELL_CANONICAL__`（jsoncpp 风格规范化）；
///   * 长页面滚动 + 输入框 + 剪贴板，验滚轮/输入/剪贴板通道。
///
/// 所有调用也会经桥回到 Dart，因此在「信息 → 日志」里能看到同一批记录。
library;

/// 收藏项里代表这个页面的伪地址（不联网，命中后走 `loadHtml`）。
const String kBridgeTestUrl = 'cx://bridge-test';

/// 返回测试页 HTML（自包含，不依赖任何外部资源）。
String bridgeTestHtml() => '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>桥测试页</title>
<style>
  :root { color-scheme: light dark; }
  * { box-sizing: border-box; }
  body { margin: 0; padding: 14px 14px 40px; font: 14px/1.5 -apple-system, "Segoe UI", "Microsoft YaHei", sans-serif; }
  h1 { font-size: 17px; margin: 0 0 4px; }
  .sub { opacity: .65; font-size: 12px; margin-bottom: 12px; }
  section { border: 1px solid rgba(128,128,128,.35); border-radius: 10px; padding: 10px; margin-bottom: 10px; }
  h2 { font-size: 14px; margin: 0 0 8px; }
  button { font: inherit; padding: 6px 10px; margin: 0 6px 6px 0; border-radius: 8px; border: 1px solid rgba(128,128,128,.5); background: transparent; cursor: pointer; }
  button:active { transform: translateY(1px); }
  button.primary { border-color: #1e6fbf; color: #1e6fbf; }
  code, pre { font-family: ui-monospace, Consolas, monospace; font-size: 12px; }
  pre { background: rgba(128,128,128,.12); border-radius: 8px; padding: 8px; overflow: auto; max-height: 220px; white-space: pre-wrap; word-break: break-all; }
  .ok { color: #0a8f3c; } .bad { color: #c5221f; } .dim { opacity: .6; }
  input { font: inherit; padding: 6px 8px; width: 100%; border-radius: 8px; border: 1px solid rgba(128,128,128,.5); background: transparent; }
  .tall { height: 1200px; margin-top: 8px; border-radius: 8px; background: repeating-linear-gradient(180deg, rgba(30,111,191,.10) 0 40px, transparent 40px 80px); position: relative; }
  .tall span { position: sticky; top: 4px; display: inline-block; padding: 2px 6px; font-size: 12px; }
  .row { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
</style>
</head>
<body>
<h1>桥测试页</h1>
<div class="sub">本页由 App 内置（loadData 注入），页内能调到的桥与真实网站一致。每次调用同时会写进 App 的「信息 → 日志」。</div>

<section>
  <h2>1. 环境自检</h2>
  <div class="row">
    <button class="primary" onclick="runSelfTest()">selfTest()</button>
    <button onclick="showTypes()">对象/方法清单</button>
    <button onclick="clearLog()">清空结果</button>
  </div>
  <pre id="env">（未运行）</pre>
</section>

<section>
  <h2>2. 宿主调用（Dart 侧实现）</h2>
  <button onclick="call('user.info')">user.info</button>
  <button onclick="call('env.device')">env.device</button>
  <button onclick="call('env.app')">env.app</button>
  <button onclick="call('host.cookie.count')">host.cookie.count</button>
  <button onclick="call('host.clipboard.get')">host.clipboard.get</button>
  <button onclick="call('host.clipboard.set',{text:'来自桥测试页 '+new Date().toLocaleTimeString()})">host.clipboard.set</button>
  <button onclick="call('host.storage.set',{key:'probe',value:'1'})">storage.set</button>
  <button onclick="call('host.storage.get',{key:'probe'})">storage.get</button>
  <button onclick="call('no.such.op')">未注册方法</button>
</section>

<section>
  <h2>3. 官方形态的桥</h2>
  <button onclick="postNote('androidjsbridge')">androidjsbridge.postNotification</button>
  <button onclick="postNote('jsBridge')">jsBridge.postNotification</button>
  <button onclick="callTitle()">androidjsbridge.getTitle</button>
  <button onclick="callJava('getScrollTop')">javaJs.getScrollTop</button>
  <button onclick="triggerNote()">jsBridge.trigger('TEST')</button>
</section>

<section>
  <h2>4. 交卷签名复刻</h2>
  <button onclick="doSign()">__CX_SHELL_SIGN__({param:'submitExam_x'})</button>
  <button onclick="doMd5()">__CX_SHELL_MD5__('abc')</button>
  <button onclick="doCanonical()">__CX_SHELL_CANONICAL__(…)</button>
  <pre id="sign">（未运行）</pre>
</section>

<section>
  <h2>5. 滚动 / 输入 / 剪贴板</h2>
  <div class="row">
    <button onclick="window.scrollBy(0, 400)">向下 400</button>
    <button onclick="window.scrollTo(0, 0)">回到顶部</button>
    <span class="dim">scrollY = <b id="sy">0</b></span>
  </div>
  <p><input id="inp" placeholder="在这里输入，验证键盘与输入框事件是否正常"></p>
  <div class="tall"><span>⬇ 继续往下滚，验证滚轮/触摸板</span></div>
</section>

<section>
  <h2>结果</h2>
  <pre id="log">（等待调用）</pre>
</section>

<script>
  function ts() { return new Date().toLocaleTimeString(); }
  function log(ok, name, data) {
    var el = document.getElementById('log');
    var tag = ok === true ? 'OK ' : (ok === false ? 'ERR' : '·  ');
    var cls = ok === true ? 'ok' : (ok === false ? 'bad' : 'dim');
    var line = '[' + ts() + '] <span class="' + cls + '">' + tag + '</span> ' + name +
      (data === undefined ? '' : '  ' + JSON.stringify(data));
    el.innerHTML = line + '\\n' + el.innerHTML;
    if (window.__CX_SHELL__) window.__CX_SHELL__.log('test:' + name, data);
  }
  function clearLog() { document.getElementById('log').innerHTML = '（已清空）'; }

  function showTypes() {
    var names = ['androidjsbridge','javaJs','jsBridge','JsBridge','nativebridge','nbsJsBridge','CXJSBridge','__CX_SHELL__'];
    var out = {};
    names.forEach(function (n) { out[n] = typeof window[n]; });
    var methods = {};
    ['androidjsbridge','jsBridge','javaJs'].forEach(function (n) {
      var o = window[n];
      methods[n] = o ? Object.keys(o).filter(function (k) { return typeof o[k] === 'function'; }) : null;
    });
    var text = '对象：' + JSON.stringify(out, null, 2) + '\\n\\n方法：' + JSON.stringify(methods, null, 2);
    document.getElementById('env').textContent = text;
    log(null, '清单', out);
  }

  function runSelfTest() {
    if (!window.__CX_SHELL__) { log(false, 'selfTest', 'window.__CX_SHELL__ 不存在：桥未注入'); return; }
    try {
      var r = window.__CX_SHELL__.selfTest();
      document.getElementById('env').textContent = JSON.stringify(r, null, 2);
      log(true, 'selfTest', {version: r.version});
    } catch (e) { log(false, 'selfTest', String(e)); }
  }

  function call(op, args) {
    if (!window.__CX_SHELL__) { log(false, op, '桥未注入'); return; }
    // 回调约定：成功 cb(data)，失败 cb(null, error)（见 cx_bridge.js 的 __CX_SHELL_RESOLVE）
    window.__CX_SHELL__.invoke(op, args || {}, function (data, err) {
      if (err) log(false, op, err); else log(true, op, data);
    });
  }

  function postNote(which) {
    var o = window[which];
    if (!o || typeof o.postNotification !== 'function') { log(false, which + '.postNotification', '方法不存在'); return; }
    try {
      o.postNotification('TEST_NOTE', JSON.stringify({from: 'bridge-test', at: ts()}));
      log(true, which + '.postNotification', 'TEST_NOTE 已发送');
    } catch (e) { log(false, which + '.postNotification', String(e)); }
  }

  function callTitle() {
    var o = window.androidjsbridge;
    if (!o || typeof o.getTitle !== 'function') { log(false, 'getTitle', '方法不存在'); return; }
    try { log(true, 'getTitle', o.getTitle()); } catch (e) { log(false, 'getTitle', String(e)); }
  }

  function callJava(m) {
    var o = window.javaJs;
    if (!o || typeof o[m] !== 'function') { log(false, 'javaJs.' + m, '方法不存在'); return; }
    try { log(true, 'javaJs.' + m, o[m]()); } catch (e) { log(false, 'javaJs.' + m, String(e)); }
  }

  function triggerNote() {
    var o = window.jsBridge;
    if (!o || typeof o.trigger !== 'function') { log(false, 'jsBridge.trigger', '方法不存在'); return; }
    try { o.trigger('TEST', {ok: 1}); log(true, 'jsBridge.trigger', 'TEST'); }
    catch (e) { log(false, 'jsBridge.trigger', String(e)); }
  }

  function doSign() {
    if (typeof window.__CX_SHELL_SIGN__ !== 'function') { log(false, 'SIGN', '函数不存在'); return; }
    // cxWebRequestSign 内部走 WebCrypto → 返回 Promise，必须 await 后再取长度
    Promise.resolve()
      .then(function () {
        return window.__CX_SHELL_SIGN__({param: 'submitExam_900000001-920000011-1797000000000-'});
      })
      .then(function (sig) {
        sig = String(sig);
        document.getElementById('sign').textContent =
          '签名（' + sig.length + ' 字符，期望 172）:\\n' + sig;
        log(sig.length === 172, 'SIGN', {len: sig.length});
      })
      .catch(function (e) {
        document.getElementById('sign').textContent = '签名失败：' + e;
        log(false, 'SIGN', String(e));
      });
  }

  function doMd5() {
    if (typeof window.__CX_SHELL_MD5__ !== 'function') { log(false, 'MD5', '函数不存在'); return; }
    var v = window.__CX_SHELL_MD5__('abc');
    var ok = v === '900150983cd24fb0d6963f7d28e17f72';
    log(ok, 'MD5(abc)', {value: v, expect: '900150983cd24fb0d6963f7d28e17f72'});
  }

  function doCanonical() {
    if (typeof window.__CX_SHELL_CANONICAL__ !== 'function') { log(false, 'canonical', '函数不存在'); return; }
    var v = window.__CX_SHELL_CANONICAL__({b: '2', a: '1', c: 3, d: true, e: null});
    log(v === 'a1b2c3dtruee', 'canonical', {value: v, expect: 'a1b2c3dtruee'});
  }

  window.addEventListener('scroll', function () {
    document.getElementById('sy').textContent = String(Math.round(window.scrollY));
  }, { passive: true });

  document.getElementById('inp').addEventListener('input', function (e) {
    if (e.target.value.length % 5 === 0) log(true, 'input', {len: e.target.value.length});
  });

  runSelfTest();
</script>
</body>
</html>
''';
