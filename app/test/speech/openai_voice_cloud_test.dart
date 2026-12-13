// The person's own OpenAI-compatible /audio/transcriptions: what the request
// carries, how a refusal comes back, and that a key never goes out in the clear.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/speech/deepseek_speech.dart';
import 'package:dsh_app/speech/speech_settings.dart';
import 'package:dsh_app/speech/voice_cloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A WAV of [seconds] at 16 kHz mono PCM16 — long enough to be a recording.
Uint8List wav(int seconds) {
  final data = Uint8List(44 + 32000 * seconds);
  data.setRange(0, 4, ascii.encode('RIFF'));
  data.setRange(8, 12, ascii.encode('WAVE'));
  return data;
}

/// Sends [wav] through [respond] and hands back both the answer and what the
/// request looked like on the wire.
Future<(String?, DeepSeekSpeechFailure?, http.Request?)> sent(
  CloudAsrSettings settings, {
  required http.Response Function(http.Request) respond,
}) async {
  http.Request? seen;
  final client = MockClient((request) async {
    seen = request;
    return respond(request);
  });
  final cloud = OpenAiVoiceCloud(settings, () => client);
  try {
    final text = await cloud.transcribe(wav(1));
    return (text, null, seen);
  } on DeepSeekSpeechError catch (error) {
    return (null, error.failure, seen);
  }
}

CloudAsrSettings settings({String base = 'https://api.siliconflow.cn/v1', String key = '', String model = 'FunAudioLLM/SenseVoiceSmall'}) =>
    CloudAsrSettings(base: base, key: key, model: model);

http.Response json200(String text) =>
    http.Response(jsonEncode({'text': text}), 200, headers: {'content-type': 'application/json'});

void main() {
  setUp(() => AppLocale.use(AppLocale.zhCN));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('the request names the model, asks for JSON, says which language, and carries the audio', () async {
    final (text, failure, request) = await sent(settings(), respond: (_) => json200('  你好  '));
    expect(failure, isNull);
    expect(text, '你好');
    expect(request!.url.toString(), 'https://api.siliconflow.cn/v1/audio/transcriptions');
    expect(request.headers['content-type'], startsWith('multipart/form-data'));
    final body = latin1.decode(request.bodyBytes);
    expect(body, contains('name="model"'));
    expect(body, contains('FunAudioLLM/SenseVoiceSmall'));
    expect(body, contains('name="response_format"'));
    expect(body, contains('json'));
    // Servers that do not infer it default to English, which turns Chinese
    // speech into nonsense instead of a refusal.
    expect(body, contains('name="language"'));
    expect(body, contains('\r\nzh\r\n'));
    expect(body, contains('name="file"; filename="speech.wav"'));
    // No key, no Authorization header.
    expect(request.headers.containsKey('authorization'), isFalse);
  });

  test('a key travels as a bearer token, and English asks for English', () async {
    AppLocale.use(AppLocale.en);
    final (_, failure, request) = await sent(settings(key: 'sk-test'), respond: (_) => json200('hello'));
    expect(failure, isNull);
    expect(request!.headers['authorization'], 'Bearer sk-test');
    expect(latin1.decode(request.bodyBytes), contains('\r\nen\r\n'));
  });

  test('a key is never sent over plain http to anywhere but this machine', () async {
    final (_, failure, request) = await sent(
      settings(base: 'http://192.168.1.9:8080', key: 'sk-test'),
      respond: (_) => json200('never'),
    );
    expect(failure, DeepSeekSpeechFailure.insecure);
    expect(request, isNull, reason: 'nothing should have been sent');
  });

  test('a key to a service on this machine may go over http', () async {
    final (text, failure, request) = await sent(
      settings(base: 'http://127.0.0.1:8080/v1/', key: 'sk-test'),
      respond: (_) => json200('本地'),
    );
    expect(failure, isNull);
    expect(text, '本地');
    expect(request!.url.toString(), 'http://127.0.0.1:8080/v1/audio/transcriptions');
  });

  test('refusals keep their kind, with the service\'s own words', () async {
    const cases = {
      401: DeepSeekSpeechFailure.unauthorized,
      403: DeepSeekSpeechFailure.unauthorized,
      402: DeepSeekSpeechFailure.insufficientBalance,
      413: DeepSeekSpeechFailure.tooLarge,
      429: DeepSeekSpeechFailure.rateLimited,
      500: DeepSeekSpeechFailure.busy,
      503: DeepSeekSpeechFailure.busy,
      400: DeepSeekSpeechFailure.rejected,
    };
    for (final MapEntry(key: status, value: kind) in cases.entries) {
      final (text, failure, _) = await sent(settings(), respond: (_) => http.Response('no: $status', status));
      expect(text, isNull);
      expect(failure, kind, reason: 'HTTP $status');
    }
  });

  test('a server that answers plain text is read as text', () async {
    final (text, failure, _) = await sent(
      settings(),
      respond: (_) => http.Response.bytes(utf8.encode('你好世界'), 200),
    );
    expect(failure, isNull);
    expect(text, '你好世界');
  });

  test('an answer with no text in it is a protocol failure', () async {
    final (_, failure, _) = await sent(settings(), respond: (_) => http.Response('{"ok":true}', 200));
    expect(failure, DeepSeekSpeechFailure.protocol);
  });
}
