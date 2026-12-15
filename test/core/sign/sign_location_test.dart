import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/sign/sign_location.dart';

/// 位置库：默认播种、增删改、持久化、桥回包。
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('study_app_location_test');
    AppPaths.debugSetDataDir(tmp.path);
    await AppStore.instance.init();
  });

  tearDownAll(() {
    AppPaths.debugSetDataDir(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {
      // 忽略
    }
  });

  setUp(() async {
    await SignLocationStore.instance.debugReset();
  });

  test('默认位置：清华 / 北大 / 西安交大', () {
    final List<SignLocation> items = SignLocationStore.instance.items;
    expect(items, hasLength(3));
    expect(items.map((SignLocation l) => l.name), containsAll(<String>['清华大学', '北京大学', '西安交通大学']));
    for (final SignLocation l in items) {
      expect(l.latitude, inInclusiveRange(-90, 90));
      expect(l.longitude, inInclusiveRange(-180, 180));
    }
  });

  test('新增 / 修改 / 删除并持久化', () async {
    const SignLocation loc = SignLocation(
      id: 'test-point',
      name: '测试点',
      latitude: 39.900000,
      longitude: 116.400000,
      address: '示例地址',
      note: '备注一',
    );
    await SignLocationStore.instance.add(loc);
    expect(SignLocationStore.instance.items, hasLength(4));

    await SignLocationStore.instance.update(loc.copyWith(note: '备注二'));
    expect(SignLocationStore.instance.byId('test-point')?.note, '备注二');

    await SignLocationStore.instance.debugReload();
    expect(SignLocationStore.instance.byId('test-point')?.note, '备注二');

    await SignLocationStore.instance.remove('test-point');
    expect(SignLocationStore.instance.byId('test-point'), isNull);
    expect(SignLocationStore.instance.items, hasLength(3));
  });

  test('桥回包：result=1 + 经纬度 + 地址', () {
    const SignLocation loc = SignLocation(
      id: 'x',
      name: '示例点',
      latitude: 34.200000,
      longitude: 108.900000,
      address: '示例地址',
    );
    final Map<String, Object?> payload = loc.toBridgePayload();
    expect(payload['result'], 1);
    expect(payload['latitude'], 34.2);
    expect(payload['longitude'], 108.9);
    expect(payload['address'], '示例地址');
    expect(payload['locType'], 0);
  });

  test('读取网页位置：数字/字符串都能解析，越界返回 null', () {
    final PageLocationData? p = PageLocationData.fromJson(<String, Object?>{
      'latitude': 34.220911,
      'longitude': '108.910849',
      'address': '示例地址',
    });
    expect(p?.latitude, 34.220911);
    expect(p?.longitude, 108.910849);
    expect(p?.address, '示例地址');

    expect(
      PageLocationData.fromJson(<String, Object?>{'latitude': 999, 'longitude': 0}),
      isNull,
    );
    expect(PageLocationData.fromJson(null), isNull);
    expect(PageLocationData.fromJson(<String, Object?>{}), isNull);
  });
}
