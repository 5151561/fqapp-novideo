import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/remote_source_http_client.dart';

void main() {
  test('uses the platform trust store when no root is pinned', () {
    final client = createRemoteSourceHttpClient(pinnedCertificateBase64: '');
    addTearDown(client.close);
  });

  test('rejects a pinned root that is not base64', () {
    expect(
      () => createRemoteSourceHttpClient(pinnedCertificateBase64: 'not-base64'),
      throwsFormatException,
    );
  });

  test('rejects a pinned root that is not a certificate', () {
    expect(
      () => createRemoteSourceHttpClient(
        pinnedCertificateBase64: base64Encode(utf8.encode('not a certificate')),
      ),
      throwsFormatException,
    );
  });

  test('accepts a PEM certificate as the pinned root', () {
    final certificate = File(
      'test/fixtures/remote_source_test_ca.pem',
    ).readAsBytesSync();
    final client = createRemoteSourceHttpClient(
      pinnedCertificateBase64: base64Encode(certificate),
    );
    addTearDown(client.close);
  });
}
