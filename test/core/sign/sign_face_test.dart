import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/sign/sign_face.dart';

/// 人脸签到：faceResult 签名字段与排序（合成值，9 开头号段）。
void main() {
  const String faceId = '90000000000000000000000000000002';
  const String cid = '90000000000000000000000000000001';
  const String sc = '900sfsecret';
  const int cxtime = 1797000000000;

  test('canonical：按 key 排序拼 key+value', () {
    expect(
      SignFace.canonical(currentFaceId: faceId, cid: cid, cxtimeMs: cxtime),
      'LiveDetectionStatus1collectStatus1currentFaceId$faceId'
      'cxcid$cid'
      'cxtime$cxtime',
    );
  });

  test('signToken = md5(canonical + sc)', () {
    final String canon =
        SignFace.canonical(currentFaceId: faceId, cid: cid, cxtimeMs: cxtime);
    final String expected =
        md5.convert(utf8.encode(canon + sc)).toString();
    expect(
      SignFace.signToken(
        currentFaceId: faceId,
        cid: cid,
        sc: sc,
        cxtimeMs: cxtime,
      ),
      expected,
    );
  });

  test('buildFaceResult 字段齐全', () {
    final Map<String, Object?> r = SignFace.buildFaceResult(
      currentFaceId: faceId,
      cid: cid,
      sc: sc,
      cxtimeMs: cxtime,
    );
    expect(r['currentFaceId'], faceId);
    expect(r['LiveDetectionStatus'], 1);
    expect(r['collectStatus'], 1);
    expect(r['cxcid'], cid);
    expect(r['cxtime'], '1797000000000');
    expect('${r['signToken']}'.length, 32);
  });
}
