import 'package:flutter_test/flutter_test.dart';

// 只验证 import 能编译，不验证运行时行为。
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:xterm3/xterm.dart';
import 'package:drift/drift.dart' as drift;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:animations/animations.dart';

void main() {
  test('关键依赖在 Flutter 3.50 上可编译', () {
    expect(GptMarkdown, isNotNull);
    expect(Terminal, isNotNull);
    expect(TerminalView, isNotNull);
    expect(SharedAxisTransition, isNotNull);
    expect(drift.DatabaseConnection, isNotNull);
    expect(sqlite.sqlite3, isNotNull);
  });
}
