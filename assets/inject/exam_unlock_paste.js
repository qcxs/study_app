/* cx-inject · exam_unlock_paste
 *
 * 解除学习通考试页 UEditor（填空 / 简答 / 论述）的「只能录入不能粘贴」。
 *
 * 页面结构：
 *   隐藏域 #allowPaste=0 时，页面给每个答案编辑器注册 beforepaste 监听：
 *     editor.addListener('beforepaste', editorPaste);
 *   editorPaste 会清空待插入的 html（html.html = ""）并弹提示。
 *   监听数组在实例的 __allListeners.beforepaste（不是 _listeners），实例在 UE.instants。
 *
 * 做法：
 *   1. 对每个实例的 __allListeners.beforepaste 定义访问器：getter 返回 []、setter 忽略；
 *      环境不支持 defineProperty 时退回为每轮赋值为 []。同时 removeListener('beforepaste',
 *      window.editorPaste) 兜底，并关闭 options.disablePasteImage。
 *   2. 包裹 UE.Editor.prototype.addListener：事件名（小写包含 beforepaste）直接忽略；
 *      劫持 window.UE 赋值，UE 一出现就 sweep。
 *   3. sweep 覆盖 UE.instants/instances、window.editor.ueditor、window.editors[].ueditor。
 *   4. 页面可见时 300ms sweep，隐藏时 1500ms；visibilitychange 时立即 sweep 并调整周期，
 *      不设置总时长上限。
 *   5. 不改 #allowPaste、不动其它事件、不碰答案内容和提交链路。
 *
 * 状态：window.__CX_INJECT_PASTE__ = { version, at, cleared, dropped, locked, sweeps, wrapped }
 * 同一文档重复注入时，版本号不小于当前版本则直接返回。
 */
(function () {
  'use strict';

  var W = window;
  var VERSION = 3;
  var prev = W.__CX_INJECT_PASTE__;
  if (prev && typeof prev === 'object' && (prev.version || 0) >= VERSION) return;

  var stat = {
    version: VERSION,
    at: Date.now(),
    cleared: 0,
    dropped: 0,
    locked: 0,
    sweeps: 0,
    wrapped: false
  };
  W.__CX_INJECT_PASTE__ = stat;

  var LOCK_GET = function () { return []; };
  var LOCK_SET = function () {};

  function lockInstance(inst) {
    if (!inst) return;
    try {
      if (inst.options) inst.options.disablePasteImage = false;
    } catch (e) {}
    try {
      var all = inst.__allListeners;
      if (all) {
        var desc = Object.getOwnPropertyDescriptor(all, 'beforepaste');
        if (!desc || desc.get !== LOCK_GET) {
          var had = all.beforepaste;
          if (had && had.length) stat.cleared += had.length;
          try {
            Object.defineProperty(all, 'beforepaste', {
              configurable: true,
              enumerable: true,
              get: LOCK_GET,
              set: LOCK_SET
            });
            stat.locked++;
          } catch (e) {
            try { all.beforepaste = []; } catch (e2) {}
          }
        }
      }
    } catch (e) {}
    try {
      if (typeof inst.removeListener === 'function' && typeof W.editorPaste === 'function') {
        inst.removeListener('beforepaste', W.editorPaste);
      }
    } catch (e) {}
  }

  function hookProto(UE) {
    try {
      var proto = UE.Editor && UE.Editor.prototype;
      if (!proto || proto.__cxPasteHooked === VERSION || typeof proto.addListener !== 'function') return;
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
      proto.__cxPasteHooked = VERSION;
      stat.wrapped = true;
    } catch (e) {}
  }

  function sweep() {
    var UE = W.UE;
    if (!UE) return;
    stat.sweeps++;
    var pool = UE.instants || UE.instances || {};
    for (var k in pool) {
      if (Object.prototype.hasOwnProperty.call(pool, k)) lockInstance(pool[k]);
    }
    if (W.editor && W.editor.ueditor) lockInstance(W.editor.ueditor);
    if (Object.prototype.toString.call(W.editors) === '[object Array]') {
      for (var i = 0; i < W.editors.length; i++) {
        var e = W.editors[i];
        if (e && e.ueditor) lockInstance(e.ueditor);
      }
    }
    hookProto(UE);
  }

  try {
    var _ue = W.UE;
    var ueDesc = Object.getOwnPropertyDescriptor(W, 'UE');
    if (!ueDesc || ueDesc.configurable) {
      Object.defineProperty(W, 'UE', {
        configurable: true,
        enumerable: true,
        get: function () { return _ue; },
        set: function (v) {
          _ue = v;
          try { sweep(); } catch (e) {}
          try { setTimeout(sweep, 0); } catch (e) {}
        }
      });
    }
    if (_ue) sweep();
  } catch (e) {}

  var timer = null;
  function schedule() {
    try { if (timer) clearInterval(timer); } catch (e) {}
    var hidden = false;
    try { hidden = document.visibilityState === 'hidden'; } catch (e) {}
    timer = setInterval(function () {
      try { sweep(); } catch (e) {}
    }, hidden ? 1500 : 300);
  }
  try {
    document.addEventListener('visibilitychange', function () {
      try { sweep(); } catch (e) {}
      schedule();
    }, false);
  } catch (e) {}
  schedule();
})();