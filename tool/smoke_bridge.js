// cx_bridge.js 的 Node 侧冒烟测试：不依赖 Flutter/设备，验证注入脚本自身的行为。
// 运行: node tool/smoke_bridge.js
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const shim = fs.readFileSync(path.join(here, '..', 'assets', 'bridge', 'cx_bridge.js'), 'utf8');

const posted = [];
const events = [];
// 注入脚本里的轮询（forceAndroidDevice / patchAppUtils）用 setInterval，
// Node 侧不真等：把回调收集起来，需要时手动 tick（见文件末尾的页面桥用例）。
const intervals = [];

function makeElement() {
  return {
    addEventListener(type, fn, capture) {
      events.push({ target: 'document', type, capture: !!capture });
    },
    removeEventListener() {},
  };
}

const documentObj = {
  ...makeElement(),
  visibilityState: 'visible',
  hidden: false,
  webkitHidden: false,
};

const sandbox = {
  console,
  JSON,
  Date,
  Object,
  Array,
  String,
  Number,
  Proxy,
  setTimeout,
  setInterval: function (fn, ms) {
    intervals.push({ fn: fn, ms: ms });
    return intervals.length;
  },
  clearInterval: function () {},
  document: documentObj,
};
sandbox.window = sandbox;
sandbox.screen = { width: 720, height: 1280 };
sandbox.navigator = { userAgent: 'node-smoke-ua' };
// cxWebRequestSign 要 WebCrypto + base64 + TextEncoder（浏览器里天然有，Node 用全局实现）
sandbox.crypto = globalThis.crypto;
sandbox.atob = globalThis.atob;
sandbox.btoa = globalThis.btoa;
sandbox.TextEncoder = globalThis.TextEncoder;
sandbox.TextDecoder = globalThis.TextDecoder;
sandbox.devicePixelRatio = 1;
sandbox.innerWidth = 720;
sandbox.innerHeight = 1280;
sandbox.outerWidth = 800;
sandbox.outerHeight = 1400;
sandbox.addEventListener = function (type, fn, capture) {
  events.push({ target: 'window', type, capture: !!capture });
};
sandbox.removeEventListener = function () {};
sandbox.CxBridgeHost = {
  postMessage(text) {
    posted.push(JSON.parse(text));
  },
};

sandbox.window.__CX_SHELL_CONFIG__ = {
  suppressVisibilityEvents: true,
  allowCopyPaste: true,
  maskAutomation: true,
  fakeScreenMetrics: true,
  screen: { width: 1080, height: 2400, dpr: 2.75 },
};

// 签到页的「同设备重复签到」标记：注入脚本要在 document-start 把它清掉。
// 这里给一份带两条 key 的假 localStorage（一条 pptactive*，一条无关）。
const store = new Map([
  ['pptactive9000000001', '2020-01-01 00:00:00  测试  900000001  9000000001'],
  ['unrelated', 'keep-me'],
]);
sandbox.localStorage = {
  get length() { return store.size; },
  key: (i) => [...store.keys()][i],
  getItem: (k) => (store.has(k) ? store.get(k) : null),
  setItem: (k, v) => store.set(k, String(v)),
  removeItem: (k) => store.delete(k),
  clear: () => store.clear(),
};

const context = vm.createContext(sandbox);
vm.runInContext(shim, context);

const w = sandbox.window;
assert.ok(w.__CX_SHELL__, '__CX_SHELL__ 未安装');
assert.strictEqual(w.__CX_SHELL__.version, '1.0.0');

// 桥对象存在性
for (const name of ['androidjsbridge', 'javaJs', 'JsBridge', 'nativebridge', 'nbsJsBridge', 'CXJSBridge']) {
  assert.strictEqual(typeof w[name], 'object', `${name} 不是对象`);
}

// 官方 androidjsbridge 三个方法
for (const m of ['getFirstImage', 'getTitle', 'postNotification']) {
  assert.strictEqual(typeof w.androidjsbridge[m], 'function', `androidjsbridge.${m} 缺失`);
}

// javaJs 45 个方法全部可调用
const javaJsMethods = [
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
  'updateVoiceTime', 'wordSaveCloud',
];
assert.strictEqual(javaJsMethods.length, 45);
for (const m of javaJsMethods) {
  assert.strictEqual(typeof w.javaJs[m], 'function', `javaJs.${m} 缺失`);
}

// 调用 -> 上报 req -> resolve 回调
posted.length = 0;
let got = null;
w.javaJs.readyDom('x');
assert.strictEqual(posted.length, 1, 'readyDom 没有上报');
const req = posted[0];
assert.strictEqual(req.t, 'req');
assert.strictEqual(req.op, 'bridge.javaJs.readyDom');

w.javaJs.getScrollTop(function (value) { got = value; });
const req2 = posted[1];
assert.ok(req2.id.startsWith('c'), 'id 格式不对');
w.__CX_SHELL_RESOLVE({ id: req2.id, ok: true, data: 0 });
assert.strictEqual(got, 0, '回调没有拿到返回值');

// 未知方法不应抛异常
assert.doesNotThrow(() => w.javaJs.someUnknownMethodDefinitelyNotInDex(1, 2, 3));

// ---- CLIENT_FORM_SIGN：考试页「进入考试 / 交卷」的签名回调 ----
// 页面流程：注册 window[funckey] → postNotification('CLIENT_FORM_SIGN', payload)
//         → 官方 native 算 paramToken/signToken 后回调 → 页面才 GET examcheck、跳答题页。
// 桥必须在这里完成回调，否则页面永远停在考试须知页。
posted.length = 0;
const FUNCKEY = 'startExam_900000001-920000011-1797000000000';
let signArgs = null;
w[FUNCKEY] = function (...args) {
  signArgs = args;
};
w.jsBridge.postNotification('CLIENT_FORM_SIGN', {
  data: { param: FUNCKEY },
  typeFlag: JSON.stringify({ type: 'startExam', funckey: FUNCKEY }),
  signConfig: {},
});
for (let i = 0; i < 300 && !signArgs; i++) await new Promise((r) => setTimeout(r, 10));
assert.ok(signArgs, 'CLIENT_FORM_SIGN 没有回调 window[funckey]（页面会卡在考试须知页）');
assert.strictEqual(signArgs.length, 7, '回调参数个数应为 7');
assert.strictEqual(signArgs[2].length, 172, 'paramToken 应为 172 字符（RSA-1024/SHA256 base64）');
assert.strictEqual(signArgs[3].length, 32, 'signToken 应为 32 位 hex');
assert.strictEqual(signArgs[4], 1, 'result 应为 1');
assert.ok(
  posted.some((p) => p.op === 'bridge.notification'),
  '通知没有同时上报给 Dart（日志/记账仍需要）',
);

// 网页验证补丁
assert.strictEqual(documentObj.visibilityState, 'visible');
assert.strictEqual(sandbox.screen.width, 1080, 'screen.width 未伪装');
assert.strictEqual(sandbox.devicePixelRatio, 2.75, 'dpr 未伪装');
assert.strictEqual(sandbox.navigator.webdriver, false, 'webdriver 未遮蔽');
assert.strictEqual(sandbox.outerWidth, sandbox.innerWidth, 'outerWidth 未归零');

const captureEvents = events.filter((e) => e.capture).map((e) => `${e.target}:${e.type}`);
for (const t of ['visibilitychange', 'blur', 'pagehide']) {
  assert.ok(captureEvents.includes(`window:${t}`), `window 未在捕获阶段吞 ${t}`);
  assert.ok(captureEvents.includes(`document:${t}`), `document 未在捕获阶段吞 ${t}`);
}

// selfTest / probe / log
posted.length = 0;
w.__CX_SHELL__.probe('visibilitychange', { hidden: true });
assert.strictEqual(posted[0].t, 'probe');
w.__CX_SHELL__.log('hello');
assert.strictEqual(posted[1].t, 'log');

const self = w.__CX_SHELL__.selfTest();
assert.strictEqual(self.version, '1.0.0');
assert.strictEqual(self.bridges.androidjsbridge, 'object');
assert.strictEqual(self.screen.width, 1080);
assert.strictEqual(self.patched.visibility, true);
assert.strictEqual(self.patched.copyPaste, true);
assert.ok(self.methods.javaJs.every((s) => s.endsWith(':true')));

// 签到本地防重标记：pptactive* 必须被清掉，无关 key 必须保留
assert.strictEqual(self.patched.signLocalMark, 1, '没清 pptactive* 标记');
assert.strictEqual(sandbox.localStorage.getItem('pptactive9000000001'), null);
assert.strictEqual(sandbox.localStorage.getItem('unrelated'), 'keep-me', '误删了无关 key');

// 重复注入必须是幂等
vm.runInContext(shim, context);
assert.strictEqual(w.__CX_SHELL__.version, '1.0.0');

// ---- 页面自带 CXJSBridge.js：`_jsBridgeReady` 必须补一次 ----
// 页面桥 device 默认 ios，native 调 setDevice('android')
// 才会触发 `_jsBridgeReady()`（真正的 bind + 业务起点），而 setDevice 内部
// `try{_jsBridgeReady()}catch{}` 会吞异常 —— jQuery 没加载时页面第一行
// `$('#ifopenAddress')` 抛错，device 却已切到 android，之后不再重试：
// 表现就是页面**永久空白、零请求**。这里模拟「第一次抛错，之后正常」。
const tick = intervals[intervals.length - 1].fn;
let readyCalls = 0;
const pageBridge = {
  device: 'ios',
  callbackDict: {},
  bind: function (name, cb) {
    (this.callbackDict[name] = this.callbackDict[name] || []).push(cb);
  },
  trigger: function () {},
  postNotification: function () {},
  setDevice: function (device) {
    this.device = device;
    try { w._jsBridgeReady(); } catch (e) { /* 官方实现就是吞掉 */ }
  },
};
w.jsBridge = pageBridge;
w._jsBridgeReady = function () {
  readyCalls++;
  if (readyCalls === 1) throw new Error('$ is not defined'); // jQuery 还没加载
  w.jsBridge.bind('CLIENT_BARCODE_SCANNER', function () {});
};
tick();
assert.strictEqual(pageBridge.device, 'android', '未切到 android 分支');
assert.ok(
  pageBridge.callbackDict.CLIENT_BARCODE_SCANNER,
  '_jsBridgeReady 抛错后没有重试（页面会一直空白、不发请求）',
);
assert.strictEqual(readyCalls, 2, '第一次抛错 + 重试一次应共调用 2 次');
tick();
assert.strictEqual(readyCalls, 2, '已就绪的页面不许重复跑 _jsBridgeReady（会重复提交签到）');

console.log('smoke OK');
console.log(JSON.stringify(self, null, 2).slice(0, 600));
