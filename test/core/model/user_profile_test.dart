import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/core/ui/cx_image.dart';
import 'package:study_app/core/ui/user_avatar.dart';

void main() {
  // 头像要联网，测试里一律走首字降级路径
  setUpAll(() => UserAvatar.networkEnabled = false);

  group('UserProfile', () {
    test('头像地址按 uid 拼', () {
      expect(UserProfile.avatarUrlFor('900000001'), 'https://photo.chaoxing.com/p/900000001_120');
      expect(UserProfile.avatarUrlFor('900000001', size: 80),
          'https://photo.chaoxing.com/p/900000001_80');
      expect(UserProfile.avatarUrlFor(''), '');
    });

    test('抓到的头像优先，抓不到才用 uid 拼', () {
      const UserProfile a = UserProfile(uid: '1', avatar: 'https://x/y.jpg');
      expect(a.avatarUrl, 'https://x/y.jpg');
      const UserProfile b = UserProfile(uid: '1');
      expect(b.avatarUrl, contains('photo.chaoxing.com/p/1_120'));
    });

    test('fromJson 容忍多种字段名与类型', () {
      final UserProfile p = UserProfile.fromJson(<Object?, Object?>{
        'puid': 900000001,
        'nick': '张三',
        'pic': 'https://photo.chaoxing.com/p/900000001_80',
        'schoolname': '示例大学图书馆',
        'fid': 22868,
      });
      expect(p.uid, '900000001');
      expect(p.name, '张三');
      expect(p.avatar, contains('_80'));
      expect(p.school, '示例大学图书馆');
      expect(p.fid, '22868');
    });

    test('fromJson 缺 uid 时用 fallbackUid', () {
      final UserProfile p =
          UserProfile.fromJson(<Object?, Object?>{'name': 'x'}, fallbackUid: '42');
      expect(p.uid, '42');
    });

    test('空字段没有可见内容', () {
      expect(UserProfile.empty.visible, isFalse);
      expect(const UserProfile(uid: '', name: '  ').visible, isFalse);
    });

    test('toJson / fromJson 往返', () {
      const UserProfile a = UserProfile(
        uid: '1', name: 'n', avatar: 'a', school: 's', uname: 'u', fid: 'f', updatedAt: 9,
      );
      final UserProfile b = UserProfile.fromJson(a.toJson());
      expect(b.toJson().toString(), a.toJson().toString());
    });
  });

  group('UserAvatar', () {
    testWidgets('头像请求带 Referer（photo.chaoxing.com 防盗链）', (WidgetTester tester) async {
      UserAvatar.networkEnabled = true;
      addTearDown(() => UserAvatar.networkEnabled = false);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: UserAvatar(
            url: 'https://photo.chaoxing.com/p/900000001_120',
            name: '张',
          ),
        ),
      ));
      final CxImage img = tester.widget<CxImage>(find.byType(CxImage));
      expect(img.headers['Referer'], 'https://i.chaoxing.com/');
    });

    testWidgets('没有地址/关闭网络时显示首字', (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: UserAvatar(name: '张三', size: 40))),
      ));
      expect(find.text('张'), findsOneWidget);
    });

    testWidgets('没有名字时显示人形图标', (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: UserAvatar())),
      ));
      expect(find.byIcon(Icons.person), findsOneWidget);
    });

    testWidgets('给了地址但网络关闭也走降级（不抛异常）', (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Center(
            child: UserAvatar(url: 'https://photo.chaoxing.com/p/1_120', name: 'AB'),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(find.text('A'), findsOneWidget);
    });

    testWidgets('onTap 可点', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(child: UserAvatar(name: 'X', onTap: () => taps++)),
        ),
      ));
      await tester.tap(find.byType(UserAvatar));
      expect(taps, 1);
    });
  });
}