import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kacha/ai_client.dart';

class Headers implements HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value;
  @override
  set contentType(ContentType? value) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Response extends Stream<List<int>> implements HttpClientResponse {
  Response(this.statusCode, this.source);
  @override
  final int statusCode;
  final Stream<List<int>> source;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => source.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Request implements HttpClientRequest {
  Request(this.response);
  final Response response;
  final bytes = <int>[];
  @override
  final headers = Headers();
  @override
  bool followRedirects = true;
  @override
  void add(List<int> data) => bytes.addAll(data);
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Client implements HttpClient {
  Client(this.request, {this.onClose});
  final Request request;
  final void Function()? onClose;
  Uri? destination;
  bool closed = false;
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    destination = url;
    return request;
  }

  @override
  void close({bool force = false}) {
    if (closed) return;
    closed = true;
    onClose?.call();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final endpoint = Uri.parse('https://model.example/chat/completions');
  Stream<String> ask(AiClient ai, {Uri? uri}) => ai.ask(
    endpoint: uri ?? endpoint,
    key: 'test-only-key',
    model: 'test-model',
    prompt: 'Summarize',
    text: 'Test fixture only',
  );

  test('SSE handles split UTF-8 and sends only user-approved text', () async {
    final body = utf8.encode(
      'data: {"choices":[{"delta":{"content":"你好"}}]}\n\n'
      'data: {"choices":[{"delta":{"content":" world"}}]}\n\n'
      'data: [DONE]\n\n',
    );
    final request = Request(
      Response(200, Stream.fromIterable(body.map((byte) => [byte]))),
    );
    final client = Client(request);
    await HttpOverrides.runZoned(() async {
      expect(await ask(AiClient()).join(), '你好 world');
    }, createHttpClient: (_) => client);
    expect(client.destination, endpoint);
    expect(request.followRedirects, false);
    final payload = jsonDecode(utf8.decode(request.bytes)) as Map;
    final messages = payload['messages'] as List;
    expect((messages.last['content'] as List).single['type'], 'text');
    expect(client.closed, true);
  });

  test('rejects redirects without leaking the key to another host', () async {
    final request = Request(Response(302, const Stream.empty()));
    final client = Client(request);
    await HttpOverrides.runZoned(() async {
      await expectLater(
        ask(AiClient()).toList(),
        throwsA(isA<HttpException>()),
      );
    }, createHttpClient: (_) => client);
    expect(request.followRedirects, false);
    expect(client.destination, endpoint);
    expect(client.closed, true);
  });

  test('rejects insecure endpoints before creating a connection', () async {
    var connected = false;
    await HttpOverrides.runZoned(
      () async {
        await expectLater(
          ask(AiClient(), uri: Uri.parse('http://model.example')).toList(),
          throwsA(isA<FormatException>()),
        );
      },
      createHttpClient: (_) {
        connected = true;
        throw StateError('Must not connect');
      },
    );
    expect(connected, false);
  });

  test('cancel closes an active streaming connection', () async {
    final stream = StreamController<List<int>>();
    final client = Client(
      Request(Response(200, stream.stream)),
      onClose: () {
        stream.addError(const SocketException('Connection closed'));
        unawaited(stream.close());
      },
    );
    final ai = AiClient();
    await HttpOverrides.runZoned(() async {
      final finished = expectLater(
        ask(ai).toList(),
        throwsA(isA<SocketException>()),
      );
      await Future<void>.delayed(Duration.zero);
      ai.cancel();
      expect(client.closed, true);
      await finished;
    }, createHttpClient: (_) => client);
  });
}
