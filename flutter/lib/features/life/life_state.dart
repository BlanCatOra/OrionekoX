import 'package:material_ui/material_ui.dart';

@immutable
class LifeTodoItem {
  const LifeTodoItem({
    required this.id,
    required this.title,
    required this.done,
    this.dueLabel,
  });

  final String id;
  final String title;
  final bool done;
  final String? dueLabel;

  LifeTodoItem copyWith({bool? done}) {
    return LifeTodoItem(
      id: id,
      title: title,
      done: done ?? this.done,
      dueLabel: dueLabel,
    );
  }
}

@immutable
class LifeNoteItem {
  const LifeNoteItem({
    required this.id,
    required this.text,
    required this.tag,
  });

  final String id;
  final String text;
  final String tag;
}

@immutable
class LifeWeatherSnapshot {
  const LifeWeatherSnapshot({
    required this.city,
    required this.tempC,
    required this.condition,
    required this.lowC,
    required this.highC,
  });

  final String city;
  final int tempC;
  final String condition;
  final int lowC;
  final int highC;
}

@immutable
class LifeJournalEntry {
  const LifeJournalEntry({
    required this.dateLabel,
    required this.title,
    required this.body,
  });

  final String dateLabel;
  final String title;
  final String body;
}

@immutable
class LifeListeningTrack {
  const LifeListeningTrack({
    required this.title,
    required this.artist,
    required this.isPlaying,
  });

  final String title;
  final String artist;
  final bool isPlaying;
}

class LifeController extends ChangeNotifier {
  LifeController({
    this.togetherDays = 418,
    this.togetherSince = '2025.09.22',
    this.weather = const LifeWeatherSnapshot(
      city: '东京 · 涩谷',
      tempC: 16,
      condition: '晴间多云',
      lowC: 11,
      highC: 19,
    ),
    this.journal = const LifeJournalEntry(
      dateLabel: '11 月 14 日 · 周六',
      title: '秋末整理与安静的下午',
      body:
          '把零散的阅读批注重新归档了一遍。窗外风很轻，写完这一轮页面重构后，准备泡一杯热茶，把之前搁置的长文草稿接着往下写几段。',
    ),
    this.listening = const LifeListeningTrack(
      title: 'Gymnopédie No. 1',
      artist: 'Erik Satie',
      isPlaying: true,
    ),
  });

  final int togetherDays;
  final String togetherSince;
  final LifeWeatherSnapshot weather;
  final LifeJournalEntry journal;
  final LifeListeningTrack listening;

  final List<LifeTodoItem> _todos = <LifeTodoItem>[
    const LifeTodoItem(id: 't1', title: '核对本周书单批注', done: true, dueLabel: '上午'),
    const LifeTodoItem(id: 't2', title: '整理旅行证件与车票', done: false, dueLabel: '18:30'),
    const LifeTodoItem(id: 't3', title: '买牛奶与手冲滤纸', done: false, dueLabel: '顺路'),
  ];

  final List<LifeNoteItem> _notes = <LifeNoteItem>[
    const LifeNoteItem(id: 'n1', text: '把阳台的迷迭香往里挪一点，夜里降温。', tag: '琐事'),
    const LifeNoteItem(id: 'n2', text: '下周二前把旧相机电池充好电。', tag: '备忘'),
    const LifeNoteItem(id: 'n3', text: '“留白不是空无，而是呼吸的余地。”', tag: '摘录'),
  ];

  List<LifeTodoItem> get todos => List<LifeTodoItem>.unmodifiable(_todos);
  List<LifeNoteItem> get notes => List<LifeNoteItem>.unmodifiable(_notes);

  int get completedTodoCount => _todos.where((item) => item.done).length;

  void toggleTodo(String id) {
    final index = _todos.indexWhere((item) => item.id == id);
    if (index == -1) return;
    _todos[index] = _todos[index].copyWith(done: !_todos[index].done);
    notifyListeners();
  }

  void addQuickTodo(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    _todos.insert(
      0,
      LifeTodoItem(
        id: 't_${DateTime.now().millisecondsSinceEpoch}',
        title: trimmed,
        done: false,
        dueLabel: '今天',
      ),
    );
    notifyListeners();
  }
}
