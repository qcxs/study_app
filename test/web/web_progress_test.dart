import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/web/web_progress.dart';

/// 网页加载进度条回归：Windows 枚举名 / Android 百分比 / 异常值。
void main() {
  test('Windows LoadingState：navigationCompleted → 1（之前卡 0.15 的根因）', () {
    expect(progressForWindowsLoadingStateName('navigationCompleted'), 1.0);
    expect(progressForWindowsLoadingStateName('loading'), 0.15);
    expect(progressForWindowsLoadingStateName('none'), 0.0);
  });

  test('Windows：兼容旧判断里的 loaded / finish，未知状态给 0', () {
    expect(progressForWindowsLoadingStateName('loaded'), 1.0);
    expect(progressForWindowsLoadingStateName('finished'), 1.0);
    expect(progressForWindowsLoadingStateName('completed'), 1.0);
    expect(progressForWindowsLoadingStateName('weird'), 0.0);
    expect(progressForWindowsLoadingStateName(''), 0.0);
  });

  test('normalizeWebProgress：夹到 0..1；99% 及以上视为完成 1.0', () {
    expect(normalizeWebProgress(0), 0.0);
    expect(normalizeWebProgress(0.15), 0.15);
    expect(normalizeWebProgress(0.5), 0.5);
    expect(normalizeWebProgress(0.985), 0.985);
    expect(normalizeWebProgress(0.99), 1.0);
    expect(normalizeWebProgress(0.995), 1.0);
    expect(normalizeWebProgress(1), 1.0);
  });

  test('normalizeWebProgress：越界 / NaN 不崩', () {
    expect(normalizeWebProgress(-0.2), 0.0);
    expect(normalizeWebProgress(1.5), 1.0);
    expect(normalizeWebProgress(double.nan), 0.0);
  });
}
