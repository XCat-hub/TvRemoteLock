import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/tv_models.dart';

/// Validates that a remote server base URL uses HTTPS (allowing loopback HTTP
/// only for local development / Android emulator testing).
Uri parseAndValidateServerBaseUri(String rawUrl) {
  final trimmed = rawUrl.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) {
    throw const TvApiException(
      statusCode: 400,
      errorCode: 'invalid_argument',
      message: 'Invalid server URL.',
    );
  }
  final isHttps = uri.scheme == 'https';
  final isLocalHttp = uri.scheme == 'http' &&
      (uri.host == 'localhost' ||
          uri.host == '127.0.0.1' ||
          uri.host == '10.0.2.2');
  if (!isHttps && !isLocalHttp) {
    throw const TvApiException(
      statusCode: 400,
      errorCode: 'invalid_argument',
      message: 'Server URL must use HTTPS.',
    );
  }
  return uri;
}

/// Executes a JSON HTTP request and decodes the UTF-8 JSON body or throws
/// a structured [TvApiException].
Future<dynamic> sendJsonHttp({
  required http.Client client,
  required String method,
  required Uri uri,
  Map<String, String>? headers,
  Map<String, dynamic>? body,
  required Duration timeout,
}) async {
  final request = http.Request(method.toUpperCase(), uri);
  request.headers['Accept'] = 'application/json';
  if (headers != null) {
    request.headers.addAll(headers);
  }
  if (body != null) {
    request.headers['Content-Type'] = 'application/json; charset=utf-8';
    request.bodyBytes = utf8.encode(jsonEncode(body));
  }

  http.StreamedResponse streamed;
  try {
    streamed = await client.send(request).timeout(timeout);
  } on TimeoutException {
    throw const TvApiException(
      statusCode: 504,
      errorCode: 'timeout',
      message: 'Request timed out.',
    );
  } on SocketException catch (e) {
    throw TvApiException(
      statusCode: 0,
      errorCode: 'network_error',
      message: e.message,
    );
  } on http.ClientException catch (e) {
    throw TvApiException(
      statusCode: 0,
      errorCode: 'network_error',
      message: e.message,
    );
  } on HandshakeException catch (e) {
    throw TvApiException(
      statusCode: 0,
      errorCode: 'network_error',
      message: e.message,
    );
  }

  final response = await http.Response.fromStream(streamed);
  final text = utf8.decode(response.bodyBytes, allowMalformed: true);

  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw TvApiException.fromHttpResponse(
      response.statusCode,
      text,
      headers: response.headers,
    );
  }

  if (text.trim().isEmpty) {
    return <String, dynamic>{};
  }

  try {
    return jsonDecode(text);
  } on FormatException {
    throw const TvApiException(
      statusCode: 500,
      errorCode: 'invalid_response',
      message: 'Invalid JSON response.',
    );
  }
}
