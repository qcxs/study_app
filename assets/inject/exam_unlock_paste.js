/* cx-inject · exam_unlock_paste
 *
 * 解除学习通考试页 UEditor（填空 / 简答 / 论述）的「只能录入不能粘贴」。
 *
 * ── 页面结构 ──
 *   隐藏域：<input type="hidden" id="allowPaste" value="0">      ← 服务端下发的考试配置
 *   页面内联脚本对**每个**答案编辑器都做了：
 *     var editor884455058 = UE.getEditor('answerEditor8844550581',
 *           {'initialFrameHeight':56,'toolbars':[],'pasteplain':true,
 *            'disablePasteImage':true,'disableDraggable':true});   // 富媒体框禁止粘贴
 *     if (parseInt($('#allowPaste').val()) == 0) {
 *       editor884455058.addListener('beforepaste', editorPaste);
 *     }
 *   拦截面本身：
 *     function editorPaste(o, html) { html.html = ""; $.toast({content: I18N.notAllowPaste}); return false; }
 *   —— UEditor 的 beforepaste 里 `html.html` 就是待插入内容，清空它 = 什么都不插。
 *   监听存在实例的 `__allListeners.beforepaste`（**不是** `_listeners`）；
 *   实例在 `UE.instants`（**不是** `UE.instances`）。
 *
 * ── 做法 ──
 *   ① `inst.__allListeners.beforepaste = []`：整个清空（拦截面就在里面，一次到位）；
 *   ② `inst.removeListener('beforepaste', window.editorPaste)` 兜一手，防不同 UE 版本存法不同；
 *   ③ `inst.options.disablePasteImage = false`：把「富媒体框禁止粘贴」的开关也关掉；
 *   ④ 包一层 `UE.Editor.prototype.addListener`：之后新建的编辑器不再接受 beforepaste 注册
 *      （页面重渲染题目会重建实例）；
 *   ⑤ 300ms 清扫 + 拦 `window.UE` 赋值瞬间各扫一次。
 *
 * 不做「像不像拦截面」的启发式筛选 —— 直接清空。代价是同一实例上其它 beforepaste
 * 处理器（脱敏/清洗）也会失效；考试答案框是纯文本、`pasteplain:true`，这个代价可接受。
 * 不改 `#allowPaste`，不动其它事件，不碰答案内容与提交链路。
 * 幂等：`window.__CX_INJECT_PASTE__` 哨兵。
 */
(function () {
  'use strict';

  var W = window;
  if (W.__CX_INJECT_PASTE__) return;

  var stat = { at: Date.now(), cleared: 0, dropped: 0, sweeps: 0 };
  W.__CX_INJECT_PASTE__ = stat;

  function fix(inst) {
    if (!inst) return;
    try {
      // ③ 富媒体框「禁止粘贴图片」的开关
      if (inst.options) inst.options.disablePasteImage = false;
    } catch (e) {}
    try {
      // ① 整个清空（最省事、也最不容易漏）
      var all = inst.__allListeners;
      if (all && all.beforepaste) {
        if (all.beforepaste.length) stat.cleared += all.beforepaste.length;
        all.beforepaste = [];
      }
    } catch (e) {}
    try {
      // ② 兜底：不同 UE 版本可能把监听另存一份
      if (typeof inst.removeListener === 'function' && typeof W.editorPaste === 'function') {
        inst.removeListener('beforepaste', W.editorPaste);
      }
    } catch (e) {}
  }

  function hookProto(UE) {
    try {
      var proto = UE.Editor && UE.Editor.prototype;
      if (!proto || proto.__cxPasteHooked || typeof proto.addListener !== 'function') return;
      var origAdd = proto.addListener;
      proto.addListener = function (types) {
        try {
          if (String(types).toLowerCase().indexOf('beforepaste') >= 0) {
            stat.dropped++;
            return this;
          }
        } catch (e) {}
        return origAdd.apply(this, arguments);
      };
      proto.__cxPasteHooked = true;
    } catch (e) {}
  }

  function sweep() {
    var UE = W.UE;
    if (!UE) return;
    stat.sweeps++;
    var pool = UE.instants || UE.instances || {};
    for (var k in pool) {
      if (Object.prototype.hasOwnProperty.call(pool, k)) fix(pool[k]);
    }
    // 参考实现里的「自定义编辑器」入口（本页没有，保留兼容）
    if (W.editor && W.editor.ueditor) fix(W.editor.ueditor);
    if (Object.prototype.toString.call(W.editors) === '[object Array]') {
      for (var i = 0; i < W.editors.length; i++) {
        var e = W.editors[i];
        if (e && e.ueditor) fix(e.ueditor);
      }
    }
    hookProto(UE);
  }

  // UE 出现的那一刻就扫（我们的脚本在 document-start 跑，UE 一般后到；
  // 但设置页开关会给「已经加载好的页面」再注入一次，所以先把现值接过来）
  try {
    var _ue = W.UE;
    var desc = Object.getOwnPropertyDescriptor(W, 'UE');
    if (!desc || desc.configurable) {
      Object.defineProperty(W, 'UE', {
        configurable: true,
        enumerable: true,
        get: function () {
          return _ue;
        },
        set: function (v) {
          _ue = v;
          try {
            sweep();
          } catch (e) {}
        }
      });
    }
    if (_ue) sweep();
  } catch (e) {}

  var t0 = Date.now();
  var iv = setInterval(function () {
    try {
      sweep();
    } catch (e) {}
    // 30 分钟后停：考试页早加载完了，别长期挂着定时器
    if (Date.now() - t0 > 30 * 60 * 1000) clearInterval(iv);
  }, 300);
})();