import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

/// compact 模板的解析与占位符替换。
///
/// 对应原生 `OxHarnessAdapter.requestCompact` 的模板分支：
/// - `{session}` 换成桥接会话 id，按 shell 单引号规则转义
/// - `{cwd}` 固定换成 `.`（原生就是这么写的，不是换成配置里的 cwd）
///
/// 模板只在「未配置桥接地址」时生效；已配置地址走桥接 `/compact` 端点。
void main() {
  OxHarnessConnectionConfig config({
    String endpoint = '',
    String compactCommand = '',
    String cwd = '/some/cwd',
  }) {
    return OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: endpoint,
      compactCommand: compactCommand,
      cwd: cwd,
    );
  }

  group('hasCompactCommand', () {
    test('空模板为 false', () {
      expect(config().hasCompactCommand, isFalse);
    });

    test('只含空白为 false', () {
      expect(config(compactCommand: '   \n\t ').hasCompactCommand, isFalse);
    });

    test('有内容为 true', () {
      expect(config(compactCommand: '/compact').hasCompactCommand, isTrue);
    });
  });

  group('resolveCompactCommand 占位符替换', () {
    test('空模板返回空串', () {
      expect(config().resolveCompactCommand(session: 'abc'), '');
    });

    test('{session} 换成单引号包裹的会话 id', () {
      final c = config(compactCommand: 'claude --resume {session} /compact');
      expect(
        c.resolveCompactCommand(session: 'sess-123'),
        "claude --resume 'sess-123' /compact",
      );
    });

    test('空会话 id 换成空引号对', () {
      final c = config(compactCommand: 'run {session}');
      expect(c.resolveCompactCommand(session: ''), "run ''");
    });

    test('会话 id 含单引号时按 shell 规则转义', () {
      final c = config(compactCommand: 'run {session}');
      // 原生的 shellQuote：'a'b' → 'a'\''b'
      expect(c.resolveCompactCommand(session: "a'b"), r"run 'a'\''b'");
    });

    test('{cwd} 固定换成点，不换成配置里的 cwd', () {
      final c = config(compactCommand: 'cd {cwd} && compact', cwd: '/real/dir');
      expect(c.resolveCompactCommand(session: 's'), 'cd . && compact');
    });

    test('同时替换 {session} 与 {cwd}', () {
      final c = config(compactCommand: 'cd {cwd} && resume {session}');
      expect(
        c.resolveCompactCommand(session: 'x'),
        "cd . && resume 'x'",
      );
    });

    test('同一占位符出现多次全部替换', () {
      final c = config(compactCommand: '{session} {session}');
      expect(c.resolveCompactCommand(session: 'k'), "'k' 'k'");
    });

    test('没有占位符时原样返回', () {
      final c = config(compactCommand: '/compact --now');
      expect(c.resolveCompactCommand(session: 'ignored'), '/compact --now');
    });

    test('模板首尾空白被裁掉', () {
      final c = config(compactCommand: '  /compact  ');
      expect(c.resolveCompactCommand(), '/compact');
    });
  });

  group('compactCommand 参与配置传递', () {
    test('默认值为空串', () {
      expect(config().compactCommand, '');
    });

    test('copyWith 可设置', () {
      final c = config().copyWith(compactCommand: '/compact');
      expect(c.compactCommand, '/compact');
    });

    test('copyWith 不传时保留原值', () {
      final c = config(compactCommand: '/keep').copyWith(endpoint: 'http://x');
      expect(c.compactCommand, '/keep');
    });
  });

  group('已配置地址时不走模板', () {
    test('isConfigured 为 true 时模板不参与主路径', () {
      final c = config(
        endpoint: 'http://127.0.0.1:8080',
        compactCommand: '/should-not-run',
      );
      // isConfigured 是主路径的判断依据：为 true 时走桥接端点。
      expect(c.isConfigured, isTrue);
      expect(c.hasCompactCommand, isTrue);
      // 两者可以同时为真，但调用方按 isConfigured 优先走桥接。
    });
  });
}
