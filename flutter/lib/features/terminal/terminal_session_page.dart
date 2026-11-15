import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class _TerminalTabSession {
  _TerminalTabSession({
    required this.id,
    required this.name,
    required this.shell,
    required this.cwd,
    required this.containerName,
    required this.connected,
    required this.runningCommand,
    required this.exitCode,
    required this.lines,
  });

  final String id;
  final String name;
  final String shell;
  String cwd;
  final String containerName;
  bool connected;
  String? runningCommand;
  int? exitCode;
  final List<String> lines;
}

class TerminalSessionPage extends StatefulWidget {
  const TerminalSessionPage({
    super.key,
    this.providers,
  });

  final OxAppProviders? providers;

  @override
  State<TerminalSessionPage> createState() => _TerminalSessionPageState();
}

class _TerminalSessionPageState extends State<TerminalSessionPage> {
  int _activeIndex = 0;
  bool _displayPaused = false;
  bool _passwordMode = false;
  String _cursorStyle = 'Block';
  late final TextEditingController _cmdCtrl;

  final List<_TerminalTabSession> _sessions = <_TerminalTabSession>[
    _TerminalTabSession(
      id: 'term_1',
      name: 'build-runner',
      shell: '/bin/zsh',
      cwd: '~/workspace/orionekox',
      containerName: 'ox-debian:12.8',
      connected: true,
      runningCommand: 'flutter test --no-pub',
      exitCode: null,
      lines: <String>[
        '[19:40:01] \$ flutter analyze lib',
        'Analyzing lib... No issues found! (ran in 2.4s)',
        '[19:40:05] \$ flutter test --no-pub',
        '00:04 +98: All tests passed!',
      ],
    ),
    _TerminalTabSession(
      id: 'term_2',
      name: 'ox-container',
      shell: '/bin/sh',
      cwd: '/root/harness',
      containerName: 'ox-debian:12.8',
      connected: false,
      runningCommand: null,
      exitCode: 0,
      lines: <String>[
        '[18:55:10] \$ ls -la /root/harness',
        'drwxr-xr-x  4 root root 128 Nov 14 18:55 .',
        '[exit 0] 连接已断开，保留最后已知输出',
      ],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _cmdCtrl = TextEditingController(
      text: widget.providers?.terminalDraft ?? '',
    );
  }

  @override
  void dispose() {
    _cmdCtrl.dispose();
    super.dispose();
  }

  _TerminalTabSession get _current => _sessions[_activeIndex];

  void _submitCommand() {
    final cmd = _cmdCtrl.text.trim();
    if (cmd.isEmpty) return;
    setState(() {
      _current.lines.add('\$ ${_passwordMode ? '••••••' : cmd}');
      _current.lines.add('[ok] 已投递至 ${_current.shell} (${_current.cwd})');
      _current.runningCommand = null;
      _current.exitCode = 0;
      _cmdCtrl.clear();
      widget.providers?.updateTerminalDraft('');
    });
  }

  void _newSession() {
    setState(() {
      _sessions.add(
        _TerminalTabSession(
          id: 'term_${DateTime.now().millisecondsSinceEpoch}',
          name: 'shell-${_sessions.length + 1}',
          shell: '/bin/zsh',
          cwd: '~',
          containerName: 'ox-debian:12.8',
          connected: true,
          runningCommand: null,
          exitCode: 0,
          lines: <String>['[ready] 新终端会话已建立'],
        ),
      );
      _activeIndex = _sessions.length - 1;
    });
  }

  void _closeCurrentTab() {
    if (_sessions.length <= 1) return;
    setState(() {
      _sessions.removeAt(_activeIndex);
      if (_activeIndex >= _sessions.length) {
        _activeIndex = _sessions.length - 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final s = _current;

    return OxPageScaffold(
      title: '终端与容器会话',
      subtitle: '${s.shell} · ${s.cwd} · 光标 $_cursorStyle',
      trailing: OxButton(
        label: '+ 新会话',
        tone: OxButtonTone.ghost,
        onPressed: _newSession,
      ),
      children: [
        _buildSessionTabs(t),
        SizedBox(height: sp.sm),
        _buildStatusBar(t, s),
        SizedBox(height: sp.sm),
        _buildLogViewport(t, s),
        SizedBox(height: sp.sm),
        _buildControlsRow(t, s),
        SizedBox(height: sp.sm),
        Row(
          children: [
            Expanded(
              child: OxTextField(
                controller: _cmdCtrl,
                hint: '输入命令（支持中文与后台草稿恢复）…',
                obscureText: _passwordMode,
                mono: true,
                onChanged: (v) => widget.providers?.updateTerminalDraft(v),
              ),
            ),
            SizedBox(width: sp.sm),
            OxButton(
              label: '执行',
              tone: OxButtonTone.tintedCapsule,
              onPressed: _submitCommand,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSessionTabs(OxThemeTokens t) {
    final sp = t.spacing;
    return Wrap(
      spacing: sp.xs + 2,
      runSpacing: sp.xs + 2,
      children: List<Widget>.generate(_sessions.length, (i) {
        final s = _sessions[i];
        return OxButton(
          label: s.name,
          tone: i == _activeIndex ? OxButtonTone.primary : OxButtonTone.secondary,
          onPressed: () => setState(() => _activeIndex = i),
        );
      }),
    );
  }

  Widget _buildStatusBar(OxThemeTokens t, _TerminalTabSession s) {
    return OxCard(
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OxBadge(
            label: s.connected ? '已连接 ${s.containerName}' : '已断开',
            tone: s.connected ? OxBadgeTone.success : OxBadgeTone.warning,
          ),
          if (s.runningCommand != null)
            OxBadge(label: '运行中: ${s.runningCommand}', tone: OxBadgeTone.accent)
          else if (s.exitCode != null)
            OxBadge(
              label: 'exit ${s.exitCode}',
              tone: s.exitCode == 0 ? OxBadgeTone.success : OxBadgeTone.danger,
            ),
          if (_displayPaused)
            const OxBadge(label: '显示已暂停（后台继续）', tone: OxBadgeTone.warning),
        ],
      ),
    );
  }

  Widget _buildLogViewport(OxThemeTokens t, _TerminalTabSession s) {
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(sp.md),
      decoration: BoxDecoration(
        color: t.colors.readingSurface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: t.colors.borderStrong),
      ),
      child: SelectableText(
        s.lines.join('\n'),
        style: t.typography.mono,
      ),
    );
  }

  Widget _buildControlsRow(OxThemeTokens t, _TerminalTabSession s) {
    final sp = t.spacing;
    return Wrap(
      spacing: sp.xs + 2,
      runSpacing: sp.xs + 2,
      children: [
        if (!s.connected)
          OxButton(
            label: '重连',
            onPressed: () => setState(() => s.connected = true),
          ),
        OxButton(
          label: _displayPaused ? '恢复显示' : '暂停显示',
          tone: OxButtonTone.secondary,
          onPressed: () => setState(() => _displayPaused = !_displayPaused),
        ),
        if (s.runningCommand != null)
          OxButton(
            label: '停止命令',
            tone: OxButtonTone.danger,
            onPressed: () => setState(() {
              s.runningCommand = null;
              s.exitCode = 130;
              s.lines.add('^C [exit 130] 命令已停止');
            }),
          ),
        OxButton(
          label: _passwordMode ? '明文输入' : '密码输入',
          tone: OxButtonTone.ghost,
          onPressed: () => setState(() => _passwordMode = !_passwordMode),
        ),
        OxButton(
          label: '切换光标',
          tone: OxButtonTone.ghost,
          onPressed: () => setState(() {
            _cursorStyle = _cursorStyle == 'Block' ? 'Bar' : 'Block';
          }),
        ),
        if (_sessions.length > 1)
          OxButton(
            label: '关闭标签',
            tone: OxButtonTone.ghost,
            onPressed: _closeCurrentTab,
          ),
      ],
    );
  }
}
