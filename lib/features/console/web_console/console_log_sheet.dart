import 'package:flutter/material.dart';

import 'package:study_app/diag/bridge_log.dart';
import 'package:study_app/features/console/web_console/console_format.dart';

/// 桥日志 bottom sheet。
Future<void> showConsoleLogSheet(
  BuildContext context, {
  required BridgeLog log,
  required bool hasSelfTest,
  required String selfTestText,
  required Future<void> Function() onSelfTest,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        builder: (BuildContext context, ScrollController controller) {
          return AnimatedBuilder(
            animation: log,
            builder: (BuildContext context, Widget? child) {
              final List<BridgeLogEntry> entries = log.entries;
              return Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
                    child: Row(
                      children: <Widget>[
                        Text(
                          '桥日志（${entries.length}）',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        TextButton(onPressed: log.clear, child: const Text('清空')),
                        TextButton(onPressed: onSelfTest, child: const Text('自检')),
                      ],
                    ),
                  ),
                  if (hasSelfTest)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        selfTestText,
                        style: const TextStyle(fontSize: 10, fontFamily: 'monospace'),
                      ),
                    ),
                  const Divider(height: 12),
                  Expanded(
                    child: ListView.builder(
                      controller: controller,
                      itemCount: entries.length,
                      itemBuilder: (BuildContext context, int index) {
                        final BridgeLogEntry e = entries[index];
                        return ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: Text(
                            e.kindText,
                            style: TextStyle(
                              fontSize: 10,
                              fontFamily: 'monospace',
                              color: logKindColor(e.kind),
                            ),
                          ),
                          title: Text(
                            e.title,
                            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                          ),
                          subtitle: e.detail.isEmpty
                              ? null
                              : Text(
                                  e.detail,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                          trailing: Text(
                            e.timeText,
                            style: const TextStyle(fontSize: 10),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
    },
  );
}
