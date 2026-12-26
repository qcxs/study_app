import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/diag/bridge_log.dart';
import 'package:study_app/features/console/web_console/console_segment_controller.dart';
import 'package:study_app/web/host_stub.dart';

class _FakeHost extends StubWebHost {
  _FakeHost() : super(reason: 'test');

  String result = '0';
  final List<String> runJsCalls = <String>[];
  final List<String> runJsResultCalls = <String>[];

  @override
  Future<String> runJsResult(String javascript) async {
    runJsResultCalls.add(javascript);
    return result;
  }

  @override
  Future<void> runJs(String javascript) async {
    runJsCalls.add(javascript);
  }
}

void main() {
  late _FakeHost host;
  late BridgeLog log;
  late ConsoleSegmentController ctl;
  late int changed;

  setUp(() {
    host = _FakeHost();
    log = BridgeLog();
    changed = 0;
    ctl = ConsoleSegmentController(
      host: host,
      log: log,
      onChanged: () => changed++,
    );
  });

  tearDown(() {
    ctl.dispose();
    log.dispose();
  });

  test('JSON 字符串 1 → 页面自带切换，原生分段不显示', () async {
    host.result = '"1"';
    await ctl.apply(
      const <({String title, String option})>[
        (title: '作业', option: 'goWork()'),
        (title: '考试', option: 'goExam()'),
      ],
      0,
    );
    expect(host.runJsResultCalls, hasLength(1));
    expect(host.runJsCalls, isEmpty);
    expect(ctl.isEmpty, isTrue);
    expect(changed, 1);
  });

  test('页面没有自带切换 → 显示分段，默认下标越界时钳制', () async {
    await ctl.apply(
      const <({String title, String option})>[
        (title: '作业', option: 'goWork()'),
        (title: '考试', option: 'goExam()'),
      ],
      5,
    );
    expect(ctl.isEmpty, isFalse);
    expect(ctl.segments, hasLength(2));
    expect(ctl.index, 1);
    expect(changed, 1);
  });

  test('select：更新选中下标并执行页面给的 option；越界忽略', () async {
    await ctl.apply(
      const <({String title, String option})>[
        (title: '作业', option: 'goWork()'),
        (title: '考试', option: ' goExam() '),
      ],
      0,
    );
    changed = 0;
    await ctl.select(1);
    expect(ctl.index, 1);
    expect(changed, 1);
    expect(host.runJsCalls, <String>['goExam()']);
    await ctl.select(9);
    expect(ctl.index, 1);
    expect(host.runJsCalls, hasLength(1));
  });

  test('apply 空列表 / dispose 后 select 不生效', () async {
    await ctl.apply(const <({String title, String option})>[], 0);
    expect(ctl.isEmpty, isTrue);
    expect(changed, 0);
    ctl.dispose();
    await ctl.select(0);
    expect(host.runJsCalls, isEmpty);
  });
}
