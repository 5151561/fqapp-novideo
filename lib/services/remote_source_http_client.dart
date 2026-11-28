import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Builds the HTTP client used only for the remote content source.
///
/// A normal build uses the platform trust store. A controlled build may embed
/// one pinned root through `FQ_REMOTE_CA_B64`; when present it replaces the
/// platform roots, so TLS still verifies the peer certificate and host name
/// instead of accepting any certificate.
http.Client createRemoteSourceHttpClient({
  String? pinnedCertificateBase64 = const String.fromEnvironment(
    'FQ_REMOTE_CA_B64',
  ),
}) {
  final encoded = pinnedCertificateBase64?.trim() ?? '';
  if (encoded.isEmpty) return http.Client();

  final List<int> certificateBytes;
  try {
    certificateBytes = base64Decode(encoded);
  } on FormatException {
    throw const FormatException(
      'remote source pinned certificate is not valid base64',
    );
  }
  if (certificateBytes.isEmpty) {
    throw const FormatException('remote source pinned certificate is empty');
  }

  final context = SecurityContext(withTrustedRoots: false);
  try {
    context.setTrustedCertificatesBytes(certificateBytes);
  } catch (_) {
    throw const FormatException(
      'remote source pinned certificate is not a valid PEM certificate',
    );
  }
  return IOClient(HttpClient(context: context));
}
