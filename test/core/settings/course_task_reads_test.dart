import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/settings/course_task_reads.dart';

/// 课程任务本地已读库（对应官方 `TaskRedCountDatabase` 的点击置已读）回归。
void main() {
  test('内存实现：空 → 标记 → 幂等 → 副本隔离', () async {
    final CourseTaskReads reads = CourseTaskReads.memory();
    expect(reads.scope, 'memory');
    expect(reads.load(), isEmpty);
    expect(reads.isRead('9100000000001'), isFalse);
    expect(await reads.markRead(''), isFalse);

    expect(await reads.markRead('9100000000001'), isTrue);
    expect(reads.isRead('9100000000001'), isTrue);
    expect(await reads.markRead('9100000000001'), isFalse, reason: '重复标记幂等');

    final Set<String> copy = reads.load()..add('x');
    expect(copy.contains('x'), isTrue);
    expect(reads.load().contains('x'), isFalse, reason: 'load 返回副本');
  });

  test('最多保留最近 maxIds 条（旧的被淘汰）', () async {
    final CourseTaskReads reads = CourseTaskReads.memory('cap');
    for (int i = 0; i < CourseTaskReads.maxIds + 5; i++) {
      await reads.markRead('task-$i');
    }
    final Set<String> ids = reads.load();
    expect(ids.length, CourseTaskReads.maxIds);
    expect(ids.contains('task-0'), isFalse);
    expect(ids.contains('task-4'), isFalse);
    expect(ids.contains('task-5'), isTrue);
    expect(ids.contains('task-${CourseTaskReads.maxIds + 4}'), isTrue);
  });

  test('AppStore 路径：新建实例仍能读回；坏数据当空', () async {
    final CourseTaskReads a = CourseTaskReads(scope: 'ut:930000001:920000001');
    addTearDown(() async => AppStore.instance.set(a.key, null));
    await AppStore.instance.set(a.key, null);
    expect(a.key, 'course.tasks.read.ut:930000001:920000001');
    expect(a.load(), isEmpty);

    expect(await a.markRead('9100000000002'), isTrue);
    expect(AppStore.instance.getString(a.key, ''), contains('9100000000002'));
    final CourseTaskReads b = CourseTaskReads(scope: 'ut:930000001:920000001');
    expect(b.isRead('9100000000002'), isTrue);
    expect(await b.markRead('9100000000002'), isFalse);

    await AppStore.instance.set(a.key, 'not-json');
    expect(b.load(), isEmpty);
    expect(b.isRead('9100000000002'), isFalse);
  });
}
