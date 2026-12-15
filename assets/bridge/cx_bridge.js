/* =============================================================================
 * cx_bridge.js —— 学习通 H5 宿主桥接层（Flutter 侧注入）
 *
 * 设计目标
 *   1. 复刻官方包在 WebView 里注册的桥对象名字与调用风格（已从 dex 反编译确认）：
 *        - window.androidjsbridge      (WebAppViewerFragment$JsInterfaceBridge)
 *            @JavascriptInterface getFirstImage(String) / getTitle(String)
 *                                / postNotification(String, String)
 *        - window.javaJs               (Lx?8 编辑/阅读桥，方法名见 JAVAJS_METHODS)
 *        - window.JsBridge.callback()  (多处 SDK 的通用回调桥)
 *        - window.nativebridge.receiveEvent()  (腾讯系 SDK)
 *        - window.nbsJsBridge          (听云 APM，仅需存在)
 *   2. 任何未知方法都能安全应答（Proxy），不抛异常、不产生 undefined 崩溃，
 *      并把调用上报给 Flutter 记录，用于迭代补全方法表。
 *   3. 提供可开关的“网页验证”应对项：切屏/失焦抑制、复制粘贴放行、
 *      自动化特征遮蔽、屏幕参数伪装。
 *
 * 通信
 *   JS -> Dart : window.CxBridgeHost.postMessage(json)   (webview_flutter channel)
 *                window.chrome.webview.postMessage(json) (Windows WebView2)
 *                json = { t:'req'|'log'|'probe', id, op, args }
 *   Dart -> JS : __CX_SHELL_RESOLVE({ id, ok, data, error })
 *                __CX_SHELL_EMIT({ evt, payload })
 * ========================================================================== */
(function () {
  'use strict';
  if (window.__CX_SHELL__ && window.__CX_SHELL__.version) return;

  var VERSION = '1.0.0';
  var CFG = Object.assign({
    suppressVisibilityEvents: true,
    allowCopyPaste: true,
    maskAutomation: true,
    fakeScreenMetrics: true,
    fakeDeviceEnv: true
  }, window.__CX_SHELL_CONFIG__ || {});

  var seq = 0;
  var pending = {};
  var listeners = {};
  var stats = { req: 0, res: 0, probes: 0, unknown: 0 };

  function now() { return Date.now(); }

  function post(obj) {
    var s;
    try { s = JSON.stringify(obj); } catch (e) { return false; }
    try {
      // 1) flutter_inappwebview：统一通道（Android/iOS/macOS/Windows 都有）
      if (window.flutter_inappwebview &&
          typeof window.flutter_inappwebview.callHandler === 'function') {
        window.flutter_inappwebview.callHandler('cxBridge', s);
        return true;
      }
      // 2) webview_flutter 的 JavaScriptChannel
      if (window.CxBridgeHost && typeof window.CxBridgeHost.postMessage === 'function') {
        window.CxBridgeHost.postMessage(s);
        return true;
      }
      // 3) 裸 WebView2（插件直接暴露 chrome.webview 时）
      if (window.chrome && window.chrome.webview &&
          typeof window.chrome.webview.postMessage === 'function') {
        window.chrome.webview.postMessage(s);
        return true;
      }
    } catch (e) { /* ignore */ }
    return false;
  }

  function invoke(op, args, cb) {
    var id = 'c' + (++seq) + '_' + now();
    stats.req++;
    if (typeof cb === 'function') pending[id] = cb;
    var wrapped = {};
    try { wrapped = JSON.parse(JSON.stringify(args === undefined ? {} : args)); } catch (e) { wrapped = {}; }
    post({ t: 'req', id: id, op: op, args: wrapped });
    return id;
  }

  // ---------------------------------------------------------------------------
  // Dart -> JS 入口
  // ---------------------------------------------------------------------------
  window.__CX_SHELL_RESOLVE = function (msg) {
    if (!msg || !msg.id) return;
    var cb = pending[msg.id];
    delete pending[msg.id];
    stats.res++;
    if (typeof cb === 'function') {
      try {
        if (msg.ok === false) cb(null, msg.error || 'bridge error');
        else cb(msg.data);
      } catch (e) { /* ignore */ }
    }
  };

  window.__CX_SHELL_EMIT = function (msg) {
    if (!msg || !msg.evt) return;
    var arr = listeners[msg.evt];
    if (!arr) return;
    for (var i = 0; i < arr.length; i++) {
      try { arr[i](msg.payload); } catch (e) { /* ignore */ }
    }
  };

  // ---------------------------------------------------------------------------
  // 通用桥对象（Proxy：任意方法名都可用，未知调用也会被记录）
  // ---------------------------------------------------------------------------
  function makeBridge(name, known) {
    var target = {};
    (known || []).forEach(function (m) {
      target[m] = function () {
        var args = Array.prototype.slice.call(arguments);
        var cb = null;
        if (args.length && typeof args[args.length - 1] === 'function') cb = args.pop();
        return invoke('bridge.' + name + '.' + m, { args: args }, cb);
      };
    });
    function dynamic(prop) {
      return function () {
        var args = Array.prototype.slice.call(arguments);
        var cb = null;
        if (args.length && typeof args[args.length - 1] === 'function') cb = args.pop();
        return invoke('bridge.' + name + '.' + prop, { args: args }, cb);
      };
    }
    return new Proxy(target, {
      get: function (t, prop) {
        if (prop in t) return t[prop];
        if (typeof prop !== 'string') return undefined;
        if (prop === 'toString' || prop === 'valueOf') {
          return function () { return '[object ' + name + ']'; };
        }
        if (prop === 'nodeType' || prop === 'then' || prop === 'inspect') return undefined;
        return dynamic(prop);
      },
      has: function (t, prop) {
        return typeof prop === 'string' ? true : (prop in t);
      },
      set: function (t, prop, v) { if (typeof prop === 'string') t[prop] = v; return true; }
    });
  }

  // 官方 javaJs（编辑器/阅读桥）已确认的方法名，抄自 dex 反编译结果，
  // 逐个挂成真实属性，让 `typeof javaJs.xxx === 'function'` 这类探测成立。
  var JAVAJS_METHODS = [
    'addNoteHeji', 'clientscrollToCursorPos', 'connectURL', 'dealPasteTitle',
    'executeParentJs', 'getScrollTop', 'iframeCanScrollx', 'iframeScrollx',
    'isExistContent', 'isFocusTitle', 'onClickAttachment', 'onClickBtn',
    'onClickFullscreen', 'onClickVideoAttachment', 'onEditingItemStatusChanged',
    'onImageClick', 'onMarkaddClick', 'onMarktimeClick', 'onPasteEvent',
    'onReplyImageClick', 'onResult', 'onResults', 'onSelectionChanged',
    'onVideoMarktimeClick', 'onWebContentHeightChanged', 'openLabelPage',
    'openLink', 'openReplyEvent', 'openfocusPos', 'readyDom', 'refreshContent',
    'removeIframeEnd', 'reuploadFile', 'revideoTit', 'revoiceTit',
    'scrollMarkTimePos', 'sendClassStatus', 'sendCoursePPTData', 'showHint',
    'showacopyPrompt', 'showiframeForward', 'showimageForward', 'updateHeight',
    'updateVoiceTime', 'wordSaveCloud'
  ];

  // 官方 androidjsbridge 全部 @JavascriptInterface 方法（只此三个）
  var ANDROIDJSBRIDGE_METHODS = ['getFirstImage', 'getTitle', 'postNotification'];

  window.androidjsbridge = makeBridge('androidjsbridge', ANDROIDJSBRIDGE_METHODS);

  // ★ 页面自带的 CXJSBridge 在 device=='android' 时**直接调这里**
  //   （`androidjsbridge.postNotification(name, JSON.stringify(userInfo))`），
  //   绕过了 window.jsBridge 那条 shim —— 于是 CLIENT_FORM_SIGN 到了 Dart 只被记账，
  //   没人算签名、没人回调 `window[funckey]`。
  //   症状：手机端考试页点「进入考试」没反应（postNotification 发了，
  //   但 `startExam_<answerId>-<classId>-<ts>` 这个回调函数永远不被调用）。
  //   官方 native 收到 CLIENT_FORM_SIGN 就是「就地算签名 + 回调页面」，这里对齐。
  (function (ajb) {
    if (!ajb || typeof ajb.postNotification !== 'function') return;
    var origPost = ajb.postNotification;
    ajb.postNotification = function (name, userInfo) {
      try { cxHandleNativeRequest(name, userInfo); } catch (e) { /* 内部有兜底 */ }
      return origPost.apply(this, arguments);
    };
  })(window.androidjsbridge);

  window.javaJs = makeBridge('javaJs', JAVAJS_METHODS);

  // ---------------------------------------------------------------------------
  // window.jsBridge —— 官方 CXJSBridge.js 的真实实现（已从 7.0.6 加密 assets 解出并逐字节核对）
  //
  // 原实现要点：
  //   * 全局名是 jsBridge（小写 j），不是 JsBridge；
  //   * postNotification(name, userInfo)：android 走 androidjsbridge.postNotification(name, JSON)，
  //     iOS 走 jsbridge:// scheme + iframe；
  //   * bind(name, cb) / trigger(name, userInfo) 是 H5 侧的事件总线，native 回调就调 trigger；
  //   * DOMContentLoaded 时发 'jsbridge://NotificationReady' 并 trigger('jsBridgeReady')；
  //   * setDevice(device) 会调 native 注入的 _jsBridgeReady()。
  // 这里把 android 分支接到 Dart，其余语义保持一致。
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // webRequestSign —— 复刻 native 实现（libsecuritylib.so: SecurityLib.webRequestSign）
  //
  //   native 逻辑（IDA 反编译 0x7b0cc）：
  //     1) 解析入参 JSON，把顶层成员放进 std::map（= 按 key 字典序）
  //     2) 逐个拼 "key" + jsoncpp asString(value)   → 待签明文
  //     3) SHA-256 + RSA(1024) PKCS#1 v1.5 私钥签名，base64
  //   私钥内置：so 里是一段 848 字符 base64，deobfuscate 只是把首 7 字符换成
  //   "MIICeAI"、末 7 字符换成 "JQ7VBIi"。
  // ---------------------------------------------------------------------------
  var CX_RSA_PKCS8_B64 = 'MIICeAIBADANBgkqhkiG9w0BAQEFAASCAmIwggJeAgEAAoGBAKKJT8YxQ8N4HPsREJK06k4+itt6wyCbNEUN5ENNUX0XFD//sUwvM12VfE9ANz9QM2rLhtwFTM6W/TKJzeGV2zY2+6HGK3ksvR9cY3bEcnm4IRDQzDCO+srhq0n6HRUXdrjp8SVImIowzTRPvsQ4iCrfx3vOyEXM4Nn6Rh4SlMKLAgMBAAECgYB0Edy/KxU6NL91Z6VPLxUX1T/yJoPL+CnmmloE2eU0kFOstFsXjal/zi2cpr4NX6eoPznKS5qi+V5NRe2ZiBunP4SiN6WZvkwYL4XCZBElstdW3/qdV4FWtCgtBqpacfOam9dT+d0q2rA4nbbpXOWhICYKfaBBG+C8IPZGfZRh0QJBAO/lNDi62pL2spQl4To1QAZUdPK5WyIlc1NEuHlXc+asBhlwI5SHvoBHXQ8+oLl6Zmj0piS9bAUu6sJB1Zj+WSkCQQCtcqGU0H645m1UzuC/Xxonnd//6eDXHdnMiOFnWdlJ9t2MhJ4qUfBmN+XH0bej+HvRl2DHPhKsJ5UegKmI7RCTAkEA2Gu69QL9dWBCMw0JZ+3qWMuQxfkakm+e3xw8IJwY352J0yEruC/OWQQInFwvu6UFBuLPkI2jCfoNqDqkbGXqIQJBAIBvXskEbqHaN2FSY8gx0vs9A47MD6sbNpknTsmqFaWYgMu5tCkgTcRTZfpGCBcKPB2iW46OH2ONV/WjTmbPLLMCQQCKMAapcf110Kwe5H6VapWD+zC0I2nFLYYF2g/ugaNvT0udASLnEmWZLeTR5nUcfaEfwci4B4hJUAwrPJQ7VBIi';

  function cxB64ToBytes(b64) {
    var s = window.atob(b64), a = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) a[i] = s.charCodeAt(i);
    return a;
  }

  function cxBytesToB64(buf) {
    var b = new Uint8Array(buf), s = '';
    for (var i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
    return window.btoa(s);
  }

  // jsoncpp Value::asString() 的等价：字符串原样，bool → "true"/"false"，null → ""，数字 → 十进制
  function cxAsString(v) {
    if (typeof v === 'string') return v;
    if (v === true) return 'true';
    if (v === false) return 'false';
    if (v === null || v === undefined) return '';
    if (typeof v === 'number') return String(v);
    return '';
  }

  // 顶层 key 字典序，拼 key + asString(value)
  function cxCanonical(obj) {
    var keys = Object.keys(obj || {}).sort();
    var out = '';
    for (var i = 0; i < keys.length; i++) out += keys[i] + cxAsString(obj[keys[i]]);
    return out;
  }

  var __cxRsaKey = null;
  function cxImportKey() {
    if (__cxRsaKey) return __cxRsaKey;
    if (!(window.crypto && window.crypto.subtle)) {
      return Promise.reject(new Error('webcrypto unavailable'));
    }
    __cxRsaKey = window.crypto.subtle.importKey(
      'pkcs8',
      cxB64ToBytes(CX_RSA_PKCS8_B64),
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['sign']
    );
    return __cxRsaKey;
  }

  // 同步签名的等价物（异步实现，调用方用 Promise 接）
  function cxWebRequestSign(jsonOrObj) {
    var obj;
    try {
      obj = (typeof jsonOrObj === 'string') ? JSON.parse(jsonOrObj) : jsonOrObj;
    } catch (e) {
      return Promise.reject(e);
    }
    var plain = cxCanonical(obj);
    return cxImportKey().then(function (k) {
      return window.crypto.subtle.sign(
        'RSASSA-PKCS1-v1_5', k, new TextEncoder().encode(plain));
    }).then(cxBytesToB64);
  }

  // ---------------------------------------------------------------------------
  // MD5（signToken 用；WebCrypto 不支持 MD5，自带一份最小实现）
  // ---------------------------------------------------------------------------
  function cxMd5(input) {
    function rl(n, c) { return (n << c) | (n >>> (32 - c)); }
    function au(x, y) { var l = (x & 0xFFFF) + (y & 0xFFFF); return (((x >> 16) + (y >> 16) + (l >> 16)) << 16) | (l & 0xFFFF); }
    function cmn(q, a, b, x, s, t) { return au(rl(au(au(a, q), au(x, t)), s), b); }
    function ff(a, b, c, d, x, s, t) { return cmn((b & c) | (~b & d), a, b, x, s, t); }
    function gg(a, b, c, d, x, s, t) { return cmn((b & d) | (c & ~d), a, b, x, s, t); }
    function hh(a, b, c, d, x, s, t) { return cmn(b ^ c ^ d, a, b, x, s, t); }
    function ii(a, b, c, d, x, s, t) { return cmn(c ^ (b | ~d), a, b, x, s, t); }
    function toWords(str) {
      var bytes = new TextEncoder().encode(str);
      var n = bytes.length, words = [], i;
      for (i = 0; i < n; i++) words[i >> 2] = (words[i >> 2] || 0) | (bytes[i] << ((i % 4) * 8));
      words[n >> 2] = (words[n >> 2] || 0) | (0x80 << ((n % 4) * 8));
      var len = (((n + 8) >> 6) + 1) * 16;
      for (i = 0; i < len; i++) words[i] = words[i] || 0;
      words[len - 2] = (n * 8) & 0xFFFFFFFF;
      words[len - 1] = Math.floor(n / 536870912);
      return words;
    }
    var s = toWords(input);
    var a = 1732584193, b = -271733879, c = -1732584194, d = 271733878;
    for (var i = 0; i < s.length; i += 16) {
      var oa = a, ob = b, oc = c, od = d;
      a = ff(a, b, c, d, s[i], 7, -680876936); d = ff(d, a, b, c, s[i + 1], 12, -389564586);
      c = ff(c, d, a, b, s[i + 2], 17, 606105819); b = ff(b, c, d, a, s[i + 3], 22, -1044525330);
      a = ff(a, b, c, d, s[i + 4], 7, -176418897); d = ff(d, a, b, c, s[i + 5], 12, 1200080426);
      c = ff(c, d, a, b, s[i + 6], 17, -1473231341); b = ff(b, c, d, a, s[i + 7], 22, -45705983);
      a = ff(a, b, c, d, s[i + 8], 7, 1770035416); d = ff(d, a, b, c, s[i + 9], 12, -1958414417);
      c = ff(c, d, a, b, s[i + 10], 17, -42063); b = ff(b, c, d, a, s[i + 11], 22, -1990404162);
      a = ff(a, b, c, d, s[i + 12], 7, 1804603682); d = ff(d, a, b, c, s[i + 13], 12, -40341101);
      c = ff(c, d, a, b, s[i + 14], 17, -1502002290); b = ff(b, c, d, a, s[i + 15], 22, 1236535329);
      a = gg(a, b, c, d, s[i + 1], 5, -165796510); d = gg(d, a, b, c, s[i + 6], 9, -1069501632);
      c = gg(c, d, a, b, s[i + 11], 14, 643717713); b = gg(b, c, d, a, s[i], 20, -373897302);
      a = gg(a, b, c, d, s[i + 5], 5, -701558691); d = gg(d, a, b, c, s[i + 10], 9, 38016083);
      c = gg(c, d, a, b, s[i + 15], 14, -660478335); b = gg(b, c, d, a, s[i + 4], 20, -405537848);
      a = gg(a, b, c, d, s[i + 9], 5, 568446438); d = gg(d, a, b, c, s[i + 14], 9, -1019803690);
      c = gg(c, d, a, b, s[i + 3], 14, -187363961); b = gg(b, c, d, a, s[i + 8], 20, 1163531501);
      a = gg(a, b, c, d, s[i + 13], 5, -1444681467); d = gg(d, a, b, c, s[i + 2], 9, -51403784);
      c = gg(c, d, a, b, s[i + 7], 14, 1735328473); b = gg(b, c, d, a, s[i + 12], 20, -1926607734);
      a = hh(a, b, c, d, s[i + 5], 4, -378558); d = hh(d, a, b, c, s[i + 8], 11, -2022574463);
      c = hh(c, d, a, b, s[i + 11], 16, 1839030562); b = hh(b, c, d, a, s[i + 14], 23, -35309556);
      a = hh(a, b, c, d, s[i + 1], 4, -1530992060); d = hh(d, a, b, c, s[i + 4], 11, 1272893353);
      c = hh(c, d, a, b, s[i + 7], 16, -155497632); b = hh(b, c, d, a, s[i + 10], 23, -1094730640);
      a = hh(a, b, c, d, s[i + 13], 4, 681279174); d = hh(d, a, b, c, s[i], 11, -358537222);
      c = hh(c, d, a, b, s[i + 3], 16, -722521979); b = hh(b, c, d, a, s[i + 6], 23, 76029189);
      a = hh(a, b, c, d, s[i + 9], 4, -640364487); d = hh(d, a, b, c, s[i + 12], 11, -421815835);
      c = hh(c, d, a, b, s[i + 15], 16, 530742520); b = hh(b, c, d, a, s[i + 2], 23, -995338651);
      a = ii(a, b, c, d, s[i], 6, -198630844); d = ii(d, a, b, c, s[i + 7], 10, 1126891415);
      c = ii(c, d, a, b, s[i + 14], 15, -1416354905); b = ii(b, c, d, a, s[i + 5], 21, -57434055);
      a = ii(a, b, c, d, s[i + 12], 6, 1700485571); d = ii(d, a, b, c, s[i + 3], 10, -1894986606);
      c = ii(c, d, a, b, s[i + 10], 15, -1051523); b = ii(b, c, d, a, s[i + 1], 21, -2054922799);
      a = ii(a, b, c, d, s[i + 8], 6, 1873313359); d = ii(d, a, b, c, s[i + 15], 10, -30611744);
      c = ii(c, d, a, b, s[i + 6], 15, -1560198380); b = ii(b, c, d, a, s[i + 13], 21, 1309151649);
      a = ii(a, b, c, d, s[i + 4], 6, -145523070); d = ii(d, a, b, c, s[i + 11], 10, -1120210379);
      c = ii(c, d, a, b, s[i + 2], 15, 718787259); b = ii(b, c, d, a, s[i + 9], 21, -343485551);
      a = au(a, oa); b = au(b, ob); c = au(c, oc); d = au(d, od);
    }
    var hex = '';
    [a, b, c, d].forEach(function (n) {
      for (var j = 0; j < 4; j++) {
        hex += ((n >> (j * 8 + 4)) & 0x0F).toString(16) + ((n >> (j * 8)) & 0x0F).toString(16);
      }
    });
    return hex;
  }

  // ---------------------------------------------------------------------------
  // CLIENT_FORM_SIGN：页面要 native 签名时，本地算完直接回调 window[funckey]
  //   native 语义（ar2.smali K()）：
  //     paramToken = webRequestSign(data.toString())
  //     signToken  = md5( sortedKey+value(合并 data/cxcid/cxtime/paramToken) + secret )
  //     window[funckey](cxcid, cxtime, paramToken, signToken, result, checkCount, extraCode)
  // ---------------------------------------------------------------------------
  function cxHandleFormSign(userInfo) {
    var payload = userInfo;
    if (typeof payload === 'string') {
      try { payload = JSON.parse(payload); } catch (e) { return; }
    }
    if (!payload || typeof payload !== 'object') return;
    var data = payload.data || {};
    var meta = {};
    try {
      meta = (typeof payload.typeFlag === 'string') ? JSON.parse(payload.typeFlag) : (payload.typeFlag || {});
    } catch (e) { meta = {}; }
    var cfg = window.__CX_SHELL_CONFIG__ || {};
    var cxcid = cfg.cxcid || '';
    var secret = cfg.cxSecret || '';
    var cxtime = String(Date.now());

    cxWebRequestSign(JSON.stringify(data)).then(function (paramToken) {
      var m = {}, k;
      for (k in data) m[k] = cxAsString(data[k]);
      m.paramToken = paramToken;
      m.cxtime = cxtime;
      m.cxcid = cxcid;
      var keys = Object.keys(m).sort(), src = '';
      for (var i = 0; i < keys.length; i++) src += keys[i] + m[keys[i]];
      var signToken = cxMd5(src + secret);
      var fn = meta.funckey;
      if (fn && typeof window[fn] === 'function') {
        try { window[fn](cxcid, cxtime, paramToken, signToken, 1, 0, ''); } catch (e) { /* ignore */ }
      }
      invoke('bridge.sign', {
        type: meta.type || '',
        funckey: fn || '',
        paramToken: paramToken,
        signToken: signToken,
        cxtime: cxtime
      });
    }).catch(function (e) {
      invoke('bridge.sign', { error: String(e) });
    });
  }

  // 供测试/调试：window.__CX_SHELL_SIGN__(objOrJson) -> Promise<base64>
  window.__CX_SHELL_SIGN__ = cxWebRequestSign;
  window.__CX_SHELL_CANONICAL__ = cxCanonical;
  window.__CX_SHELL_MD5__ = cxMd5;

  function CxJSBridge() {
    this.device = 'android';
    // 标记「这是壳自己注入的桥」：页面自带的 CXJSBridge.js 会覆盖 window.jsBridge，
    // forceAndroidDevice 只对页面桥补调 _jsBridgeReady()（见那里的注释）。
    this.__cxOwn = true;
    this.callbackDict = {};
    this.notificationDict = {};
  }

  CxJSBridge.prototype.bind = function (name, callback) {
    if (!this.callbackDict[name]) this.callbackDict[name] = [];
    this.callbackDict[name].push(callback);

    // 登录确认页（passport2/toauthlogin）点了「登录」才 bind CLIENT_LOGIN_STATUS，
    // 然后等 native 推送 {status:1} 才去 POST /authlogin。
    // 官方 App 的 native 会主动推一次；这里就是那一刻：
    //   * assumeLoggedIn=true  → 推 {status:1}，页面立刻完成授权；
    //   * assumeLoggedIn=false → 推 {status:0}，页面提示未登录（保持真实语义）。
    if (name === 'CLIENT_LOGIN_STATUS') {
      var cfg = {};
      try { cfg = window.__CX_SHELL_CONFIG__ || {}; } catch (e) { cfg = {}; }
      var status = (cfg.assumeLoggedIn === false) ? 0 : 1;
      var self = this;
      setTimeout(function () {
        try { self.trigger('CLIENT_LOGIN_STATUS', { status: status }); } catch (e) { /* ignore */ }
      }, 60);
    }
  };

  CxJSBridge.prototype.unbind = function (name, callback) {
    var list = this.callbackDict[name];
    if (!list) return;
    if (arguments.length === 1) {
      delete this.callbackDict[name];
      return;
    }
    for (var i = 0; i < list.length; i++) {
      if (list[i] === callback) { list.splice(i, 1); break; }
    }
    if (list.length === 0) delete this.callbackDict[name];
  };

  CxJSBridge.prototype.trigger = function (name, userInfo) {
    var list = this.callbackDict[name];
    if (!list) return;
    for (var i = 0; i < list.length; i++) {
      try { list[i](userInfo); } catch (e) { /* ignore */ }
    }
  };

  CxJSBridge.prototype.setDevice = function (device) {
    this.device = device;
    try { if (typeof window._jsBridgeReady === 'function') window._jsBridgeReady(); } catch (e) { /* ignore */ }
  };

  CxJSBridge.prototype.postNotification = function (name, userInfo) {
    var payload = userInfo;
    if (typeof payload !== 'string') {
      try { payload = JSON.stringify(userInfo === undefined ? {} : userInfo); } catch (e) { payload = '{}'; }
    }
    // ★ 有几条 CLIENT_* 是**双向**协议：页面 postNotification 之后会 bind 同名事件等 native 回推。
    // 桌面壳里没有对应的原生能力（签名除外，那个我们是真算），按「已满足」应答，
    // 否则页面就一直停在提示上（进入考试点不动）。统一走 cxHandleNativeRequest。
    cxHandleNativeRequest(name, payload);
    // 官方实现：android 分支直接调 androidjsbridge.postNotification(name, json)
    invoke('bridge.notification', { name: name, userInfo: payload });
    return true;
  };

  // 把「已满足」的结果推回页面（页面用 jsBridge.bind 接）。
  function cxReplyToPage(name, payload) {
    try {
      if (window.jsBridge && typeof window.jsBridge.trigger === 'function') {
        window.jsBridge.trigger(name, payload);
      }
    } catch (e) { /* ignore */ }
  }

  // 官方 native 对某些 CLIENT_* 的应答语义：
  //   CLIENT_FORM_SIGN          → 算 paramToken/signToken 并回调 window[funckey]
  //   CLIENT_LIMIT_KEYBOARD     → 切换「学习通输入法」后回 {result:1}
  //                                （页面据此置 customInputMethodStatus=true，否则永远提示
  //                                 「考试需选择使用学习通输入法」）
  //   CLIENT_SCREEN_MONITOR_STATUS → 屏幕共享状态，回 {result:1,status:1} 免得卡「请开启屏幕录制」
  function cxHandleNativeRequest(name, userInfo) {
    var n = String(name);
    var cfg = {};
    try { cfg = window.__CX_SHELL_CONFIG__ || {}; } catch (e) { cfg = {}; }
    // 页面 `_jsBridgeReady()` 里 postNotification('CLIENT_DEVICE_FLAG') 后会 bind 同名事件等回包。
    // 官方 native 回 {flagInfo:<deviceCode>}；这里直接读注入的账号级设备码
    // （见 core/sign_device_code.dart，按账号持久化）。
    if (n === 'CLIENT_DEVICE_FLAG') {
      setTimeout(function () {
        cxReplyToPage(n, { flagInfo: String(cfg.deviceCode || '') });
      }, 60);
      return;
    }
    // 签到页用它填姓名与 fid（`getCurrentApplyUserInfo` 读 object.name / object.fid）。
    if (n === 'CLIENT_GET_USERINFO') {
      setTimeout(function () {
        cxReplyToPage(n, {
          name: String(cfg.signUserName || ''),
          fid: String(cfg.signFid || '')
        });
      }, 60);
      return;
    }
    // 拍照签到：页面不能直接传 pan-yz（跨域），交给 Dart 侧用本地照片上传，
    // 再把整串 photoResult 回推给页面（files + signConfig）。
    if (n === 'CLIENT_CHOOSE_IMAGE') {
      invoke('host.sign.uploadPhoto', { camera: 5 }, function (res, err) {
        if (res && res.cancelled) return;
        if (err || !res || !res.photoResult) {
          var msg = err || (res && res.error) || '照片上传失败';
          try { window.jsBridge.postNotification('CLIENT_DISPLAY_MESSAGE', { message: msg }); } catch (e) { /* ignore */ }
          return;
        }
        var obj = res.photoResult;
        if (typeof obj === 'string') {
          try { obj = JSON.parse(obj); } catch (e) { /* ignore */ }
        }
        cxReplyToPage('CLIENT_CHOOSE_IMAGE_RESULT', obj);
      });
      return;
    }
    if (n === 'CLIENT_FORM_SIGN') {
      try { cxHandleFormSign(userInfo); } catch (e) { /* cxHandleFormSign 内部已有兜底 */ }
      return;
    }
    if (n === 'CLIENT_LIMIT_KEYBOARD') {
      // 页面是「先 bind 再 post」，监听器此时已就绪 → 同步回。
      cxReplyToPage(n, { result: 1 });
      return;
    }
    if (n === 'CLIENT_SCREEN_MONITOR_STATUS') {
      setTimeout(function () { cxReplyToPage(n, { result: 1, status: 1 }); }, 60);
      return;
    }
  }

  // ---------------------------------------------------------------------------
  // window.jsBridge 的兜底：
  //   * 页面自带的 CXJSBridge.js 在**顶层页**会把它覆盖成 `{}`
  //     （`/knowledge/cards` 的 jsBridge 没有 postNotification）；
  //   * 而章节页里的视频 iframe（index_wap.html）走的是
  //     `sameOriginParentWindow.jsBridge.postNotification(...)` —— 于是 TypeError、
  //     点击没反应。
  // 这里用 getter/setter 钉住：别人可以赋一个“真桥”，但不能把能力抹掉。
  // ---------------------------------------------------------------------------
  var __cxJsBridge = new CxJSBridge();
  try {
    Object.defineProperty(window, 'jsBridge', {
      configurable: true,
      get: function () { return __cxJsBridge; },
      set: function (v) {
        if (v && typeof v.postNotification === 'function') {
          __cxJsBridge = v;
        }
      }
    });
  } catch (e) {
    if (!window.jsBridge) window.jsBridge = __cxJsBridge;
  }

  // 页面自带 CXJSBridge.js 的 device 默认是 'ios'：
  //   postNotification → `jsbridge://PostNotificationWithId-N` 伪 iframe，
  //   而 WebView2 直接拦这个 scheme（控制台：Not allowed to launch 'jsbridge://…'）。
  // 症状就是**手机版课程列表点课程毫无反应**。
  // 官方 App 靠 native 调 `jsBridge.setDevice('android')` 切到 androidjsbridge 分支，
  // 这里照做；页面桥是后加载的，所以再补一轮轮询。
  // 页面桥的 device 切到 android 后，native 才算「就绪」：JSBridge.setDevice 里
  // 是 `try{context._jsBridgeReady()}catch(e){}` —— 异常被吞掉，但 device 已经改成
  // android，之后我们的判断 `device !== 'android'` 不成立 → **永远不再重试**。
  // 现场：jQuery 还没加载时 `_jsBridgeReady` 第一行
  // `$('#ifopenAddress')` 就抛错，页面 callbackDict 始终为空：不 bind、不发请求、
  // 整页空白。所以这里补「抛错就重试」，成功跑通一次后置标志，避免重复提交。
  var pageReadyDone = false;
  var forceAndroidDevice = function () {
    try {
      var jb = window.jsBridge;
      if (jb && typeof jb.setDevice === 'function' && jb.device !== 'android') {
        jb.setDevice('android');
        PATCHED.bridgeDevice = 'android';
      }
      // 只补页面自己的桥（我们注入的 CxJSBridge 带 __cxOwn，不需要 _jsBridgeReady）
      if (!pageReadyDone && jb && !jb.__cxOwn &&
          typeof window._jsBridgeReady === 'function') {
        var dict = jb.callbackDict || null;
        if (!dict || Object.keys(dict).length === 0) {
          // 抛错就跳过下面这行 → 下一轮继续重试
          window._jsBridgeReady();
        }
        pageReadyDone = true;
      }
    } catch (e) { /* 下一轮再试 */ }
  };
  forceAndroidDevice();
  try {
    document.addEventListener('DOMContentLoaded', forceAndroidDevice, false);
    window.addEventListener('load', forceAndroidDevice, false);
  } catch (e) { /* ignore */ }
  (function () {
    var n = 0;
    var iv = setInterval(function () {
      forceAndroidDevice();
      patchAppUtils();
      if (++n > 40) clearInterval(iv);   // 20 秒后不再打扰
    }, 500);
  })();

  // 版本检测放行：考试页会先过一道客户端版本闸门
  //   if ((!AppUtils.isNewVersion(101)) || (chaoXingAppFeatureVersion>0 && !AppUtils.isNewVersionNew(...)))
  //     → 「当前学习通版本过低，无法进入考试，请升级学习通版本」并 return（进不去考试）
  // 页面状态：isNewVersion()=true，isNewVersionNew()=false → 正好卡在第二项。
  // AppUtils 由 app.utils.js 后加载，所以首次 + DOMContentLoaded + load + 轮询都要补。
  // 直接把它置 true 即可。
  var patchAppUtils = function () {
    try {
      var A = window.AppUtils;
      if (!A) return;
      if (typeof A.isNewVersion === 'function') A.isNewVersion = function () { return true; };
      if (typeof A.isNewVersionNew === 'function') A.isNewVersionNew = function () { return true; };
      PATCHED.appVersion = true;
    } catch (e) { /* ignore */ }
  };
  patchAppUtils();
  try {
    document.addEventListener('DOMContentLoaded', patchAppUtils, false);
    window.addEventListener('load', patchAppUtils, false);
  } catch (e) { /* ignore */ }

  // 页面桥 device 的轮询里顺带把 AppUtils 也补一遍（见下面那个 interval）
  forceAndroidDevice();

  // 从当前网页读取位置：位置签到结果页有 #latitude/#longitude/#title；
  // 地图页再用 markerArr / BMap 中心点兜底。返回 JSON 串，读不到返回空串。
  window.__cxReadPageLocation = function () {
    function val(id) {
      var e = document.getElementById(id);
      return e ? String(e.value || '').trim() : '';
    }
    function num(s) {
      var n = parseFloat(s);
      return isFinite(n) ? n : null;
    }
    var lat = num(val('latitude'));
    var lng = num(val('longitude'));
    var address = val('title');
    if ((lat === null || lng === null) && window.markerArr && window.markerArr.length) {
      try {
        var p = String(window.markerArr[0].point || '').split('|');
        lng = num(p[0]);
        lat = num(p[1]);
        address = address || String(window.markerArr[0].title || window.markerArr[0].content || '');
      } catch (e) { /* ignore */ }
    }
    if ((lat === null || lng === null) && window.map && typeof window.map.getCenter === 'function') {
      try {
        var c = window.map.getCenter();
        lat = num(c.lat);
        lng = num(c.lng);
      } catch (e) { /* ignore */ }
    }
    if (lat === null || lng === null) return '';
    return JSON.stringify({ latitude: lat, longitude: lng, address: address });
  };

  // native -> H5 的统一入口（Dart 侧回调用它）
  window.__CX_SHELL_TRIGGER = function (name, data) {
    if (window.jsBridge && typeof window.jsBridge.trigger === 'function') {
      window.jsBridge.trigger(name, data);
    }
    var arr = listeners[name];
    if (arr) for (var i = 0; i < arr.length; i++) { try { arr[i](data); } catch (e) { /* ignore */ } }
  };

  // 页面智能识别：只回布尔标记，具体建议（含要带 cookie 拼的链接）由宿主决定。
  // 宿主在加载完成后调一次；页面是 Vue 渲染的，所以取 innerText 而不是查固定节点。
  window.__cxPageAdvice = function () {
    try {
      var t = document.body ? (document.body.innerText || '') : '';
      return JSON.stringify({
        signBlocked: /限制了参与终端|请使用App[，,]?在本课程任务下签到/.test(t),
        signLocationRequired: /此签到需要提供位置信息|请使用手机APP扫码签到/i.test(t),
        signEnvError: /签到环境异常/.test(t),
        signEnded: /签到已结束|已过教师设置的截止时间/.test(t),
        // 考试端：只做文案识别；是否提醒 / 提醒什么由宿主规则表决定
        examPcOnly: /只允许学习通APP或电脑客户端考试|电脑客户端考试/.test(t),
        examMobileOnly: /只允许手机学习通APP考试|手机学习通APP考试/.test(t),
        examVersionLow: /版本过低|请升级学习通版本/.test(t),
        examAccessAbnormal: /访问异常/.test(t),
        examInputMethod: /学习通输入法/.test(t)
      });
    } catch (e) {
      return '';
    }
  };

  // 复刻官方 “通知通道就绪” 的握手
  try {
    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', function () {
        window.jsBridge.trigger('jsBridgeReady', {});
      }, false);
    } else {
      window.jsBridge.trigger('jsBridgeReady', {});
    }
  } catch (e) { /* ignore */ }

  // 其它 SDK 期望存在的桥（保持“存在即可”，避免 undefined 崩）
  if (!window.JsBridge) {
    window.JsBridge = makeBridge('JsBridge', ['callback', 'call']);
  }
  if (!window.nativebridge) {
    window.nativebridge = makeBridge('nativebridge', ['receiveEvent', 'sendEvent']);
  }
  if (!window.nbsJsBridge) {
    window.nbsJsBridge = makeBridge('nbsJsBridge', ['context', 'invoke']);
  }
  if (!window.CXJSBridge) {
    window.CXJSBridge = makeBridge('CXJSBridge', ['invoke', 'call', 'postMessage', 'ready']);
  }

  // ---------------------------------------------------------------------------
  // 网页验证应对项
  // ---------------------------------------------------------------------------
  var PATCHED = {};

  // 1) 切屏 / 失焦 / 页面隐藏事件抑制
  if (CFG.suppressVisibilityEvents) {
    var swallow = function (e) {
      try {
        e.stopImmediatePropagation();
        e.stopPropagation();
      } catch (err) { /* ignore */ }
    };
    ['visibilitychange', 'webkitvisibilitychange', 'blur', 'pagehide',
      'freeze', 'mozvisibilitychange'].forEach(function (t) {
      try {
        window.addEventListener(t, swallow, true);
        document.addEventListener(t, swallow, true);
      } catch (e) { /* ignore */ }
    });
    try {
      Object.defineProperty(document, 'visibilityState', {
        get: function () { return 'visible'; }, configurable: true
      });
      Object.defineProperty(document, 'hidden', {
        get: function () { return false; }, configurable: true
      });
      Object.defineProperty(document, 'webkitHidden', {
        get: function () { return false; }, configurable: true
      });
      PATCHED.visibility = true;
    } catch (e) { PATCHED.visibility = false; }
  }

  // 2) 复制 / 粘贴 / 选择 放行（考试页常见禁用手法）
  if (CFG.allowCopyPaste) {
    try {
      var defang = function (name) {
        try {
          Object.defineProperty(document, name, {
            configurable: true,
            get: function () { return null; },
            set: function () { /* 吞掉页面挂的 oncopy 等 */ }
          });
        } catch (e) { /* ignore */ }
      };
      ['oncopy', 'oncut', 'onpaste', 'oncontextmenu', 'onselectstart',
        'ondragstart'].forEach(defang);
      try { document.onselectstart = null; } catch (e) { /* ignore */ }
      var allow = function (e) { try { e.stopImmediatePropagation(); } catch (err) { } };
      ['copy', 'cut', 'paste', 'contextmenu'].forEach(function (t) {
        try { document.addEventListener(t, allow, true); } catch (e) { /* ignore */ }
      });
      PATCHED.copyPaste = true;
    } catch (e) { PATCHED.copyPaste = false; }
  }

  // 2.5) 清掉页面的「同设备重复签到」本地标记（`localStorage` 的 `pptactive<activeId>`）
  //
  // 签到页只在**成功**时写这一条，之后进同一个 activeId 会先读它，命中就直接
  // 「同一设备不允许重复签到」并退出（纯前端拦截，服务端另有自己的幂等）。
  // key 只按 activeId、不含账号，而多账号共用同一个 WebView2 profile，
  // 所以 A 号签过之后 B 号也会被挡；清掉没有副作用，因此每个文档开始就清一遍。
  // 页面脚本在 body 里，注入脚本在 document-start，清完它才读，天然生效。
  if (CFG.clearSignLocalMark !== false) {
    try {
      var staleKeys = [];
      var si;
      for (si = 0; si < localStorage.length; si++) {
        var sk = localStorage.key(si);
        if (sk && sk.indexOf('pptactive') === 0) staleKeys.push(sk);
      }
      for (si = 0; si < staleKeys.length; si++) localStorage.removeItem(staleKeys[si]);
      PATCHED.signLocalMark = staleKeys.length;
    } catch (e) { PATCHED.signLocalMark = false; }
  }

  // 3) 新窗口 → 宿主里新开一个页面
  //
  // 平台默认会把 `target=_blank` / `window.open` 变成「WebView2 自带的浏览器窗口」
  // （带地址栏、前进后退那种）：跳出 App 的 UI，而且那个窗口里既没有桥也没有注入脚本。
  // 这里统一改成「通知宿主压一个新页面」——每个页面独立 WebView + 独立历史，
  // 不会把原页面的历史记录冲掉。宿主侧 op：`host.openWindow`。
  if (CFG.newWindowAsPage !== false) {
    try {
      var absUrl = function (u) {
        try { return new URL(String(u), location.href).href; } catch (e) { return String(u || ''); }
      };
      var IS_TOP = (function () { try { return window === window.top; } catch (e) { return false; } })();
      // 顶层才真的调宿主；子框架（学习通课程卡片就长在 iframe 里）先转给顶层。
      //
      // 为什么要转：子框架里 `chrome.webview.postMessage` 到不了宿主
      // （iframe 内直接 postMessage 没有反应），而顶层转发是通的。
      var openAsPage = function (u, title) {
        var url = absUrl(u);
        if (!url || !/^https?:/i.test(url)) return false;
        var t = String(title || '').slice(0, 60);
        if (IS_TOP) {
          invoke('host.openWindow', { url: url, title: t });
        } else {
          try { window.top.postMessage({ __cxOpenWindow: url, title: t }, '*'); } catch (e) { return false; }
        }
        return true;
      };
      if (IS_TOP) {
        // 子框架转过来的开页请求（只认我们自己打的标记；URL 由宿主再校验一次）
        window.addEventListener('message', function (e) {
          var d = e.data;
          if (!d || typeof d !== 'object' || typeof d.__cxOpenWindow !== 'string') return;
          invoke('host.openWindow', { url: d.__cxOpenWindow, title: typeof d.title === 'string' ? d.title : '' });
        }, false);
      }
      // window.open(url)：通知宿主开页，并回一个"假窗口"，让只调 focus/close 的页面不炸
      var lastOpenAt = 0;
      window.open = function (u) {
        if (u) { lastOpenAt = now(); openAsPage(u, ''); }
        var href = u ? absUrl(u) : '';
        return {
          closed: false,
          focus: function () { },
          blur: function () { },
          close: function () { },
          postMessage: function () { },
          opener: window,
          location: { href: href, replace: function () { } }
        };
      };
      // <a target="_blank">：只接管「新窗口」语义。
      // `_self` / `_top` / `_parent` 交给浏览器原地导航（比如「添加课程」是 _top）；
      // `javascript:` 空壳链接是页面自己 onClick 用的，碰它会点不动。
      document.addEventListener('click', function (e) {
        if (e.defaultPrevented) return;
        var el = e.target;
        while (el && el !== document && !(el.tagName === 'A' && el.href)) el = el.parentNode;
        if (!el || el === document || !el.href) return;
        var target = (el.getAttribute('target') || '').toLowerCase();
        if (!target || target === '_self' || target === '_top' || target === '_parent') return;
        var raw = el.getAttribute('href') || '';
        if (!raw || raw.charAt(0) === '#' || /^\s*javascript:/i.test(raw)) return;
        if (now() - lastOpenAt < 300) return;   // 页面刚自己 window.open 过，别开两页
        if (!openAsPage(raw, el.getAttribute('title') || el.textContent || '')) return;
        e.preventDefault();
      }, false);
      PATCHED.newWindowAsPage = true;
    } catch (e) { PATCHED.newWindowAsPage = false; }
  }

  // 4) 自动化 / 调试特征遮蔽
  if (CFG.maskAutomation) {
    try {
      Object.defineProperty(navigator, 'webdriver', {
        get: function () { return false; }, configurable: true
      });
    } catch (e) { /* ignore */ }
    try {
      // 常见 devtools 探测：outerWidth-innerWidth 差值、debugger 计时
      Object.defineProperty(window, 'outerWidth', {
        get: function () { return window.innerWidth; }, configurable: true
      });
      Object.defineProperty(window, 'outerHeight', {
        get: function () { return window.innerHeight; }, configurable: true
      });
    } catch (e) { /* ignore */ }
    if (!window.console) window.console = {};
    var noop = function () { };
    ['debug', 'info', 'warn', 'error', 'log'].forEach(function (k) {
      if (typeof window.console[k] !== 'function' && k !== 'log') window.console[k] = noop;
    });
    PATCHED.automation = true;
  }

  // 5) 屏幕参数伪装（考试页会拿屏幕尺寸/DPR 做设备指纹）
  if (CFG.fakeScreenMetrics) {
    var fake = CFG.screen || { width: 1080, height: 2400, dpr: 2.75 };
    try {
      Object.defineProperty(screen, 'width', { get: function () { return fake.width; }, configurable: true });
      Object.defineProperty(screen, 'height', { get: function () { return fake.height; }, configurable: true });
      Object.defineProperty(screen, 'availWidth', { get: function () { return fake.width; }, configurable: true });
      Object.defineProperty(screen, 'availHeight', { get: function () { return fake.height; }, configurable: true });
      Object.defineProperty(window, 'devicePixelRatio', { get: function () { return fake.dpr; }, configurable: true });
      PATCHED.screen = true;
    } catch (e) { PATCHED.screen = false; }
  }

  // ---------------------------------------------------------------------------
  // 账号资料（昵称 / 头像 / 学校）
  //
  // 学习通没有可用的"取资料"接口：PC 的 SSO userLogin.do 只认 PC 自己的会话
  // （用现有 cookie 打过去回 cookieStatus:lost），也没找到公开的 GET。
  // 页面 DOM 是唯一稳定来源 —— i.chaoxing.com 上的字段：
  //   .user-name          昵称
  //   li.user img         头像（https://photo.chaoxing.com/p/<uid>_80）
  //   .space-unit h3      学校/单位名
  // 抓到家就推给宿主（host.user.update），宿主落盘并通知 UI。
  // ---------------------------------------------------------------------------
  function pickText(sel) {
    try {
      var el = document.querySelector(sel);
      if (!el) return '';
      var t = (el.textContent || '').replace(/\s+/g, ' ').trim();
      return t.slice(0, 60);
    } catch (e) { return ''; }
  }

  function pickImg(sel) {
    try {
      var el = document.querySelector(sel);
      if (!el) return '';
      var src = el.getAttribute('src') || '';
      if (!src) return '';
      if (src.indexOf('data:') === 0) return '';
      return src.indexOf('http') === 0 ? src : new URL(src, location.href).href;
    } catch (e) { return ''; }
  }

  function collectUser() {
    var m = /(?:^|;\s*)_uid=(\d+)/.exec(document.cookie || '');
    var uid = m ? m[1] : '';
    var name = pickText('.user-name') ||
               pickText('li.user .user-name') ||
               pickText('[class*="user-name"]') ||
               pickText('.user-block .user-name');
    var avatar = pickImg('li.user img') ||
                 pickImg('.user-block img') ||
                 pickImg('img[src*="photo.chaoxing.com/p/"]');
    var school = pickText('.space-unit h3') ||
                 pickText('[class*="space-unit"] h3');
    return { uid: uid, name: name, avatar: avatar, school: school };
  }

  var m_LastUserKey = '';

  /** 抓一次并推给宿主；force=false 时内容没变就不重复推。 */
  function pushUser(force) {
    var p = collectUser();
    if (!p.name && !p.avatar) return p;            // 这一页没抓到，别乱推空值
    var key = p.uid + '|' + p.name + '|' + p.avatar + '|' + p.school;
    if (!force && key === m_LastUserKey) return p;
    m_LastUserKey = key;
    try {
      invoke('host.user.update', p, function (res) {
        if (res && res.ok === false) m_LastUserKey = '';   // 失败下次重试
      });
    } catch (e) { /* ignore */ }
    return p;
  }

  // ---------------------------------------------------------------------------
  // 对外 API
  // ---------------------------------------------------------------------------
  window.__CX_SHELL__ = {
    version: VERSION,
    config: CFG,
    patched: PATCHED,
    stats: stats,
    invoke: invoke,
    on: function (evt, cb) {
      (listeners[evt] || (listeners[evt] = [])).push(cb);
      return function () {
        var a = listeners[evt] || [];
        var i = a.indexOf(cb);
        if (i >= 0) a.splice(i, 1);
      };
    },
    log: function (msg, extra) {
      post({ t: 'log', level: 'js', msg: String(msg), extra: extra || null });
    },
    probe: function (name, payload) {
      stats.probes++;
      post({ t: 'probe', name: String(name), payload: payload || null });
    },
    requestEnv: function (cb) { return invoke('env.device', {}, cb); },
    /** 抓一次账号资料（昵称/头像/学校）并推给宿主；返回抓到的对象。 */
    collectUser: function (force) { return pushUser(force !== false); },
    selfTest: function () {
      var probe = function (name, obj) {
        try {
          return obj ? (typeof obj === 'object' ? 'object' : typeof obj) : 'undefined';
        } catch (e) { return 'error:' + name; }
      };
      return {
        version: VERSION,
        ua: navigator.userAgent,
        bridges: {
          androidjsbridge: probe('androidjsbridge', window.androidjsbridge),
          javaJs: probe('javaJs', window.javaJs),
          jsBridge: probe('jsBridge', window.jsBridge),
          JsBridge: probe('JsBridge', window.JsBridge),
          nativebridge: probe('nativebridge', window.nativebridge),
          nbsJsBridge: probe('nbsJsBridge', window.nbsJsBridge),
          CXJSBridge: probe('CXJSBridge', window.CXJSBridge),
          CxBridgeHost: probe('CxBridgeHost', window.CxBridgeHost)
        },
        methods: {
          androidjsbridge: ['getFirstImage', 'getTitle', 'postNotification'].map(function (m) {
            return m + ':' + (typeof window.androidjsbridge[m] === 'function');
          }),
          javaJs: JAVAJS_METHODS.slice(0, 8).map(function (m) {
            return m + ':' + (typeof window.javaJs[m] === 'function');
          })
        },
        patched: PATCHED,
        screen: {
          width: screen.width, height: screen.height, dpr: window.devicePixelRatio
        },
        visibility: {
          state: document.visibilityState, hidden: document.hidden
        },
        stats: stats
      };
    }
  };

  window.__CX_SHELL__.log('bridge installed v' + VERSION);

  // 自动抓一次账号资料（DOM 就绪后）。失败无副作用，下面还有手动入口：
  //   __CX_SHELL__.collectUser()
  try {
    var kick = function () { setTimeout(function () { pushUser(false); }, 1200); };
    if (document.readyState === 'complete' || document.readyState === 'interactive') kick();
    else window.addEventListener('load', kick);
    window.addEventListener('hashchange', function () {
      setTimeout(function () { pushUser(false); }, 800);
    });
  } catch (e) { /* ignore */ }
})();