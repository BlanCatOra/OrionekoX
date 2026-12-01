import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_ndjson.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

/// 收集一次事件流解析的全部回调，便于逐项断言。
class _Recorder {
  final List<String> texts = <String>[];
  final List<OxHarnessEvent> events = <OxHarnessEvent>[];
  final List<String> toolCalls = <String>[];
  final List<String> toolResults = <String>[];
  final List<String> statuses = <String>[];
  final List<String> attachments = <String>[];
  final List<Map<String, dynamic>> contexts = <Map<String, dynamic>>[];
  final List<String> sessions = <String>[];
  final List<String> errors = <String>[];
  final List<String> dones = <String>[];

  OxHarnessTurnCallbacks get callbacks => OxHarnessTurnCallbacks(
        onText: texts.add,
        onEvent: events.add,
        onToolCall: (name, args) => toolCalls.add('$name|$args'),
        onToolResult: (name, content, isError, {String? outcome}) =>
            toolResults.add('$name|$content|$isError'),
        onStatus: (state, message) => statuses.add('$state|$message'),
        onAttachment: (url, kind) => attachments.add('$url|$kind'),
        onContext: contexts.add,
        onSession: sessions.add,
        onError: errors.add,
        onDone: (text, native) => dones.add('$text|$native'),
      );
}

String _line(Map<String, dynamic> event) => '${jsonEncode(event)}\n';

void main() {
  group('NDJSON 分片与编码', () {
    test('多字节字符被切在分片边界时仍按原样还原', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      final payload = utf8.encode(
        _line(<String, dynamic>{'type': 'text', 'text': '中文分片测试'}) +
            _line(<String, dynamic>{'type': 'done', 'text': '中文分片测试'}),
      );
      // 逐字节喂入：每个多字节字符都会被切开。
      for (final byte in payload) {
        stream.addBytes(<int>[byte]);
      }
      stream.close();

      expect(recorder.texts, <String>['中文分片测试']);
      expect(recorder.dones, <String>['中文分片测试|']);
      expect(recorder.errors, isEmpty);
      expect(stream.outcome, OxHarnessStreamOutcome.done);
    });

    test('一次分片包含多条事件时逐条处理', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      final buffer = StringBuffer()
        ..write(_line(<String, dynamic>{'type': 'text', 'text': '一'}))
        ..write(_line(<String, dynamic>{'type': 'text', 'text': '二'}))
        ..write(_line(<String, dynamic>{
          'type': 'done',
          'text': '一二',
          'native_session': 'native-1',
        }));
      stream.addBytes(utf8.encode(buffer.toString()));

      expect(recorder.texts, <String>['一', '二']);
      expect(recorder.dones, <String>['一二|native-1']);
      expect(stream.outcome, OxHarnessStreamOutcome.done);
    });

    test('通用 CLI 的 delta 在收到终态之前就显示', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line({'type': 'delta', 'text': '正在读取'}));
      expect(recorder.texts, ['正在读取']);
      expect(recorder.dones, isEmpty);
      stream.addString(_line({'type': 'delta', 'text': '工作区'}));
      stream.addString(_line({'type': 'done', 'text': '正在读取工作区'}));
      expect(recorder.texts, ['正在读取', '工作区']);
      expect(recorder.dones, ['正在读取工作区|']);
    });

    test('空行被忽略，不产生空事件', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString('\n\n  \n');
      stream.addString(_line(<String, dynamic>{'type': 'text', 'text': 'x'}));
      stream.addString(_line(<String, dynamic>{'type': 'done', 'text': 'x'}));

      expect(recorder.texts, <String>['x']);
      expect(recorder.errors, isEmpty);
    });

    test('最后一行没有换行符时由 close 收尾', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(jsonEncode(<String, dynamic>{
        'type': 'done',
        'text': '无换行结尾',
      }));
      stream.close();

      expect(recorder.dones, <String>['无换行结尾|']);
      expect(stream.outcome, OxHarnessStreamOutcome.done);
    });
  });

  group('畸形事件与会话归属', () {
    test('畸形 JSON 立即失败，不静默跳过', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString('{"type":"text","text":"ok"}\n');
      stream.addString('{not json}\n');
      stream.addString(_line(<String, dynamic>{'type': 'done', 'text': 'x'}));

      expect(recorder.texts, <String>['ok']);
      expect(recorder.errors, hasLength(1));
      expect(recorder.errors.first, contains('事件格式无效'));
      expect(recorder.dones, isEmpty);
      expect(stream.outcome, OxHarnessStreamOutcome.failed);
    });

    test('事件不是 JSON 对象时同样失败', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString('["type","text"]\n');

      expect(recorder.errors, hasLength(1));
      expect(stream.outcome, OxHarnessStreamOutcome.failed);
    });

    test('事件会话标识与本轮不一致时失败', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{
        'type': 'text',
        'text': '串台内容',
        'session_id': 'oxs_bbbbbbbbbbbbbbbb',
      }));

      expect(recorder.texts, isEmpty);
      expect(recorder.errors, <String>['Harness 事件会话归属不匹配']);
      expect(stream.outcome, OxHarnessStreamOutcome.failed);
    });

    test('缺少 session_id 的事件按本轮会话处理', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{'type': 'text', 'text': 'ok'}));
      stream.addString(_line(<String, dynamic>{'type': 'done', 'text': 'ok'}));

      expect(recorder.texts, <String>['ok']);
      expect(recorder.errors, isEmpty);
    });
  });

  group('done 结束边界', () {
    test('收到 done 后立即完成，不再处理后续行', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{'type': 'text', 'text': '前'}));
      stream.addString(_line(<String, dynamic>{
        'type': 'done',
        'text': '前',
        'native_session': 'n1',
        'context': <String, dynamic>{'prompt_tokens': 12},
      }));
      // 连接没有关闭，对端继续发事件。
      stream.addString(_line(<String, dynamic>{'type': 'text', 'text': '后'}));

      expect(recorder.texts, <String>['前']);
      expect(recorder.dones, <String>['前|n1']);
      expect(recorder.contexts, hasLength(1));
      expect(stream.isFinished, isTrue);
      expect(stream.outcome, OxHarnessStreamOutcome.done);
    });

    test('done 之后 close 不再产生断流错误', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{'type': 'done', 'text': 'ok'}));
      stream.close();

      expect(recorder.errors, isEmpty);
      expect(stream.outcome, OxHarnessStreamOutcome.done);
    });

    test('连接在 done 之前结束时判为断流', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{'type': 'text', 'text': '半'}));
      stream.close();

      expect(recorder.errors, <String>['Harness 事件流在 done 之前结束']);
      expect(stream.outcome, OxHarnessStreamOutcome.truncated);
    });

    test('error 事件结束本轮并上报失败', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{
        'type': 'error',
        'message': '后端拒绝执行',
      }));

      expect(recorder.errors, <String>['后端拒绝执行']);
      expect(recorder.dones, isEmpty);
      expect(stream.outcome, OxHarnessStreamOutcome.failed);
    });

    test('session 事件更新原生会话标识', () {
      final recorder = _Recorder();
      final updates = <String>[];
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
        onNativeSession: updates.add,
      );
      stream.addString(_line(<String, dynamic>{
        'type': 'session',
        'native_session': 'native-42',
      }));
      stream.addString(_line(<String, dynamic>{
        'type': 'done',
        'text': 'ok',
        'native_session': 'native-42',
      }));

      // 原生会话标识在 session 事件与 done 各持久化一次；
      // 会话回调只由 session 事件触发，与原生实现一致。
      expect(updates, <String>['native-42', 'native-42']);
      expect(recorder.sessions, <String>['native-42']);
      expect(stream.nativeSession, 'native-42');
    });
  });

  group('事件投影', () {
    test('工具调用与结果按事件类型投影', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{
        'type': 'tool_call',
        'name': 'echo',
        'arguments': '{"text":"hi"}',
      }));
      stream.addString(_line(<String, dynamic>{
        'type': 'tool_result',
        'name': 'echo',
        'content': 'echo:hi',
        'is_error': false,
      }));
      stream.addString(_line(<String, dynamic>{
        'type': 'done',
        'text': 'ok',
      }));

      expect(recorder.toolCalls, <String>['echo|{"text":"hi"}']);
      expect(recorder.toolResults, <String>['echo|echo:hi|false']);
      expect(recorder.events, hasLength(2));
      expect(recorder.events.first.raw['arguments'], '{"text":"hi"}');
    });

    test('状态与附件事件分别投影', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{
        'type': 'status',
        'state': 'thinking',
        'message': '正在思考',
      }));
      stream.addString(_line(<String, dynamic>{
        'type': 'attachment',
        'url': 'https://example.test/a.png',
        'kind': 'remote',
      }));
      stream.addString(_line(<String, dynamic>{'type': 'done', 'text': 'ok'}));

      expect(recorder.statuses, <String>['thinking|正在思考']);
      expect(recorder.attachments, <String>['https://example.test/a.png|remote']);
    });

    test('未知事件类型保留原始事件', () {
      final recorder = _Recorder();
      final stream = OxHarnessEventStream(
        sessionId: 'oxs_aaaaaaaaaaaaaaaa',
        callbacks: recorder.callbacks,
      );
      stream.addString(_line(<String, dynamic>{
        'type': 'usage',
        'input_tokens': 7,
      }));
      stream.addString(_line(<String, dynamic>{'type': 'done', 'text': 'ok'}));

      expect(recorder.events, hasLength(1));
      expect(recorder.events.first.type, 'usage');
      expect(recorder.errors, isEmpty);
    });
  });
}
