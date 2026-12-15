import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 规范化用户在地址框里的输入。
///
/// * 去掉所有空白（含换行 —— 长地址在输入框里会折行，粘回来不能带 `\n`）；
/// * 只写域名/路径（`i.chaoxing.com/base`）时补 `https://`；
/// * 其它协议（`cx://bridge-test` 等）原样返回，交调用方决定是否支持。
String normalizeBrowserUrl(String raw) {
  final String v = raw.replaceAll(RegExp(r'\s+'), '');
  if (v.isEmpty) return '';
  if (v.startsWith('http://') || v.startsWith('https://')) return v;
  if (v.contains('://')) return v;
  return 'https://$v';
}

/// 顶部地址对话框：默认填当前网页地址，可复制 / 取消 / 跳转。
Future<String?> showConsoleUrlDialog(
  BuildContext context, {
  required String initial,
}) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext ctx) => _UrlDialog(initial: initial),
  );
}

class _UrlDialog extends StatefulWidget {
  const _UrlDialog({required this.initial});

  final String initial;

  @override
  State<_UrlDialog> createState() => _UrlDialogState();
}

class _UrlDialogState extends State<_UrlDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  )..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String url = normalizeBrowserUrl(_controller.text);
    if (url.isEmpty) return;
    Navigator.of(context).pop(url);
  }

  Future<void> _copy() async {
    final String url = _controller.text.trim();
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('地址已复制'), duration: Duration(seconds: 1)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 宽度跟随窗口：窄屏别顶到边，宽屏也别拉成一条长条（长 URL 会折行显示）。
    final double maxWidth = MediaQuery.sizeOf(context).width - 96;
    return AlertDialog(
      title: const Text('网页链接', style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: maxWidth.clamp(240.0, 520.0),
        child: TextField(
          controller: _controller,
          autofocus: true,
          // 长地址允许折行（最多 4 行），避免一行拉太长、把对话框撑成横向长条
          minLines: 1,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          style: const TextStyle(fontSize: 13.5, height: 1.4),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.link, size: 18),
            hintText: 'https://i.chaoxing.com',
          ),
        ),
      ),
      actions: <Widget>[
        TextButton.icon(
          icon: const Icon(Icons.copy, size: 16),
          label: const Text('复制'),
          onPressed: _copy,
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('跳转'),
        ),
      ],
    );
  }
}
