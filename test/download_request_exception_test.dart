import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' show CancelToken, HttpRequest, RhttpConnectionException, RhttpStatusCodeException, RhttpTimeoutException;

import 'package:namida/controller/files_download_manager.dart';

const _streamUrl = 'https://rr1---sn-test.googlevideo.com/videoplayback?ip=203.0.113.7&itag=140&c=VISIONOS';

void main() {
  final request = HttpRequest(url: _streamUrl, cancelToken: CancelToken());

  test('a refused stream keeps its status code and leaves the url out of the user text', () async {
    final error = RhttpStatusCodeException(request: request, statusCode: 403, headers: const [], body: null);
    final converted = DownloadRequestException.fromRhttp(error);
    expect(converted.statusCode, 403);
    expect(converted.userText, 'HTTP 403');
    expect(converted.userText, isNot(contains('203.0.113.7')));
    expect(converted.toString(), contains(_streamUrl));
    expect(converted.url, _streamUrl);

    await expectLater(_sendToIsolate(error), throwsArgumentError);
    final received = await _sendToIsolate(converted);
    expect(received.statusCode, 403);
  });

  test('other request errors have no status code and no url in the user text', () {
    final connection = DownloadRequestException.fromRhttp(RhttpConnectionException(request, 'network unreachable'));
    expect(connection.statusCode, isNull);
    expect(connection.userText, 'Connection error: network unreachable');

    final withUrl = DownloadRequestException.fromRhttp(RhttpConnectionException(request, 'error sending request for url ($_streamUrl)'));
    expect(withUrl.userText, 'Connection error');

    final timeout = DownloadRequestException.fromRhttp(RhttpTimeoutException(request));
    expect(timeout.userText, 'Request timed out');
    expect(timeout.userText, isNot(contains('googlevideo')));
  });
}

Future<T> _sendToIsolate<T>(T message) => Isolate.run(() => message);
