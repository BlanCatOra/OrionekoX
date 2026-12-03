import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart'
    show OxToolContext;

import 'ox_chromium_session.dart';

typedef OxBrowserTab = ({String id, String title, String url});
typedef _BrowserElement = ({int backend, String role, String name});

class OxDesktopBrowser extends ChangeNotifier {
  OxDesktopBrowser(
    this.profiles, {
    Future<OxChromiumSession> Function(Directory) startSession =
        OxChromiumSession.start,
  }) : _startSession = startSession;

  static const _largestViewport = Size(1440, 1000);

  static bool get supported =>
      !kIsWeb &&
      const {
        TargetPlatform.linux,
        TargetPlatform.windows,
      }.contains(defaultTargetPlatform) &&
      (Platform.isLinux || Platform.isWindows);
  final Directory profiles;
  final Future<OxChromiumSession> Function(Directory) _startSession;
  final frames = ValueNotifier<Uint8List?>(null);
  final pointer = ValueNotifier<Offset?>(null);
  final _tabs = <String, OxBrowserTab>{};
  final _elements = <int, _BrowserElement>{};
  final _frameTime = Stopwatch()..start();
  OxChromiumSession? _browser;
  StreamSubscription<Map<String, dynamic>>? _events;
  Timer? _navigationFrame;
  OxToolContext? _scope;
  String? _target, _pageSession, _mainFrame;
  bool _pageReady = false;
  bool _agentControls = false;
  bool _opening = false, _visible = false, _loading = false, _disposed = false;
  int _lease = 0, _snapshot = 0, _lastFrame = 0;
  int _inputEpoch = 0;
  int _documentRevision = 0;
  bool _awaitingDocumentFrame = false;
  bool _wantsPreview = false;
  bool _casting = false;
  Size? _awaitedViewport;
  Size _viewport = const Size(1120, 760);
  Future<void> _turn = Future.value();
  Future<void>? _shutdown;
  String _activity = '';

  OxBrowserTab? get activeTab => _tabs[_target];
  List<OxBrowserTab> get tabs => _tabs.values.toList(growable: false);
  Size get viewport => _viewport;
  bool get inputFrameReady =>
      ready &&
      _wantsPreview &&
      _visible &&
      frames.value != null &&
      !_awaitingDocumentFrame &&
      _awaitedViewport == null;
  bool get opening => _opening;
  bool get ready => _pageReady && _browser?.connected == true;
  bool get loading => _loading;
  bool get agentControls => _agentControls;
  String get activity => _activity;
  OxToolContext? get scope => _scope;
  bool availableTo(String agentId, String? sessionId) =>
      _agentControls &&
      _scope == (agentId: agentId, sessionId: sessionId) &&
      ready;

  Future<T> _run<T>(Future<T> Function() action) {
    final next = _turn.then((_) {
      if (_disposed || _shutdown != null) {
        throw const OxBrowserException('浏览器已关闭。');
      }
      return action();
    });
    _turn = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void setAgentControl(bool enabled) {
    final next =
        enabled && _wantsPreview && _visible && ready && _scope != null;
    if (_agentControls == next) return;
    _agentControls = next;
    _lease++;
    _elements.clear();
    pointer.value = null;
    _activity = '';
    _notify();
  }

  Future<void> open(OxToolContext scope) => _run(() async {
    if (_browser?.connected == true && _scope == scope) {
      if (!ready) await _recoverPage();
      return;
    }
    await _close();
    _opening = true;
    _scope = scope;
    _notify();
    try {
      final owner = OxHarnessDigest.sha256Hex(scope.agentId);
      final browser = await _startSession(Directory('${profiles.path}/$owner'));
      if (_disposed || _scope != scope) {
        await browser.close();
        return;
      }
      _browser = browser;
      _events = browser.events.listen(
        _receive,
        onDone: () {
          if (_disposed || !identical(_browser, browser)) return;
          _clearPage();
          _notify();
        },
      );
      await browser.command('Browser.setDownloadBehavior', {
        'behavior': 'deny',
      });
      final targets = (await browser.command(
        'Target.getTargets',
      ))['targetInfos'];
      if (targets is List) {
        for (final item in targets.whereType<Map>()) {
          _updateTarget(item);
        }
      }
      await browser.command('Target.setDiscoverTargets', {'discover': true});
      await _selectAvailablePage();
    } on Exception {
      await _close();
      rethrow;
    } finally {
      _opening = false;
      _notify();
    }
  });

  void _updateTarget(Map info) {
    final id = info['targetId'];
    final url = info['url'];
    if (id is String && url is String && info['type'] == 'page') {
      final reported = info['title'];
      final previous = _tabs[id];
      final hasTitle =
          reported is String && reported.isNotEmpty && reported != url;
      final title = hasTitle
          ? reported
          : (previous?.url == url ? previous!.title : '');
      _tabs[id] = (id: id, title: title, url: url);
    }
  }

  void _receive(Map<String, dynamic> event) {
    if (_disposed) return;
    final params = event['params'];
    if (params is! Map<String, dynamic>) return;
    switch (event['method']) {
      case 'Target.targetCreated' || 'Target.targetInfoChanged':
        if (params['targetInfo'] case final Map info) {
          _updateTarget(info);
          _notify();
        }
      case 'Target.detachedFromTarget':
        if (_pageSession != null && params['sessionId'] == _pageSession) {
          final wasReady = ready;
          _clearPage();
          if (wasReady) _schedulePageRecovery();
          _notify();
        }
      case 'Target.targetDestroyed':
        final target = params['targetId'];
        if (target is! String) return;
        _tabs.remove(target);
        if (target == _target) {
          _target = null;
          _clearPage();
          _schedulePageRecovery();
        }
        _notify();
      default:
        if (event['sessionId'] != _pageSession || _pageSession == null) return;
        switch (event['method']) {
          case 'Page.frameNavigated':
            _invalidateElements();
            if (params['frame'] case {'id': final String id}) {
              final frame = params['frame'] as Map;
              if (frame['parentId'] == null) {
                _mainFrame = id;
                _documentChanged();
                if (params['type'] == 'BackForwardCacheRestore') {
                  // 恢复缓存中的页面时没有新的 load 事件。
                  _loading = false;
                  _requestNavigationFrame();
                  _notify();
                }
              }
            }
          case 'Page.navigatedWithinDocument':
            _invalidateElements();
            if (_mainFrame == null || params['frameId'] == _mainFrame) {
              _documentChanged();
              _requestNavigationFrame();
            }
          case 'Page.frameStartedLoading':
            if (_mainFrame == null || params['frameId'] == _mainFrame) {
              _loading = true;
              _notify();
            }
          case 'Page.frameStoppedLoading':
            if (_mainFrame == null || params['frameId'] == _mainFrame) {
              _loading = false;
              _requestNavigationFrame();
              _notify();
            }
          case 'Page.loadEventFired':
            _requestNavigationFrame();
          case 'Page.screencastFrame':
            final id = params['sessionId'];
            if (id is int) {
              _ignore(_page('Page.screencastFrameAck', {'sessionId': id}));
            }
            final metadata = params['metadata'];
            final expected = _awaitedViewport ?? _viewport;
            if (metadata is! Map ||
                metadata['deviceWidth'] != expected.width ||
                metadata['deviceHeight'] != expected.height) {
              return;
            }
            final time = _frameTime.elapsedMilliseconds;
            if (!_visible ||
                _awaitingDocumentFrame ||
                (_awaitedViewport == null &&
                    frames.value != null &&
                    time - _lastFrame < 40) ||
                params['data'] is! String) {
              return;
            }
            final encoded = params['data'] as String;
            if (encoded.length > 3 * 1024 * 1024) return;
            _lastFrame = time;
            try {
              _awaitedViewport = null;
              frames.value = base64Decode(encoded);
            } on FormatException {
              // 后续帧可独立显示。
            }
        }
    }
  }

  void _clearPage() {
    _pageSession = null;
    _pageReady = false;
    _loading = false;
    _resetDocument();
    _invalidateElements();
    frames.value = null;
    setAgentControl(false);
  }

  void _schedulePageRecovery() {
    final browser = _browser;
    final owner = _scope;
    if (browser == null || owner == null) return;
    _ignore(_run<void>(() async {
      if (!identical(_browser, browser) ||
          !browser.connected ||
          _scope != owner ||
          ready) {
        return;
      }
      await _recoverPage();
    }));
  }

  Future<void> _recoverPage() async {
    _opening = true;
    _notify();
    try {
      await _selectAvailablePage();
    } finally {
      _opening = false;
      _notify();
    }
  }

  Future<void> _selectAvailablePage() async {
    final id = _target ?? _tabs.keys.firstOrNull;
    if (id == null) {
      await _newTab();
    } else {
      await _select(id);
    }
  }

  void _invalidateElements() {
    _inputEpoch++;
    _elements.clear();
    _snapshot++;
    pointer.value = null;
  }

  void _documentChanged() {
    _navigationFrame?.cancel();
    _documentRevision++;
    _awaitingDocumentFrame = _visible;
  }

  void _resetDocument() {
    _navigationFrame?.cancel();
    _documentRevision++;
    _mainFrame = null;
    _awaitingDocumentFrame = false;
    _casting = false;
  }

  void _requestNavigationFrame() {
    if (!_visible) return;
    final document = _documentRevision;
    _navigationFrame?.cancel();
    _navigationFrame = Timer(const Duration(milliseconds: 34), () {
      _ignore(
        _run<void>(() async {
          if (!_visible ||
              !_wantsPreview ||
              document != _documentRevision ||
              !ready) {
            return;
          }
          try {
            await _startPreview();
            await _refreshTabTitle(document).catchError((Object _) {});
            if (document != _documentRevision) return;
            if (_awaitingDocumentFrame || frames.value == null) {
              await _freshFrame();
            }
          } on OxBrowserException {
            if (document == _documentRevision) frames.value = null;
          } finally {
            if (document == _documentRevision && _awaitingDocumentFrame) {
              if (_awaitedViewport == null) frames.value = null;
              _awaitingDocumentFrame = false;
            }
          }
        }),
      );
    });
  }

  Future<void> _refreshTabTitle(int document) async {
    final target = _target;
    final history = await _page('Page.getNavigationHistory');
    if (_target != target || _documentRevision != document || target == null) {
      return;
    }
    final index = history['currentIndex'];
    final entries = history['entries'];
    if (index is! int ||
        entries is! List ||
        index < 0 ||
        index >= entries.length) {
      return;
    }
    if (entries[index] case {
      'title': final String title,
      'url': final String url,
    }) {
      final tab = (id: target, title: title, url: url);
      if (_tabs[target] != tab) {
        _tabs[target] = tab;
        _notify();
      }
    }
  }

  void _ignore(Future<Object?> operation) {
    unawaited(
      operation.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    );
  }

  Future<Map<String, dynamic>> _page(
    String method, [
    Map<String, dynamic> params = const {},
  ]) {
    final browser = _browser;
    final session = _pageSession;
    if (browser == null || session == null) {
      throw const OxBrowserException('先打开一个浏览器标签。');
    }
    return browser.command(method, params, session);
  }

  Future<void> setVisible(bool value) {
    if (_wantsPreview != value) _inputEpoch++;
    _wantsPreview = value;
    if (!value) setAgentControl(false);
    return _run(() async {
      if (_visible == value) return;
      _visible = value;
      if (value) {
        if (ready) await _primePreview();
      } else {
        _navigationFrame?.cancel();
        final wasCasting = _casting;
        _casting = false;
        frames.value = null;
        if (ready && wasCasting) await _page('Page.stopScreencast');
      }
    });
  }

  Future<void> _primePreview() async {
    try {
      await _startPreview();
      await _refreshTabTitle(_documentRevision).catchError((Object _) {});
      if (frames.value == null) await _freshFrame();
    } on OxBrowserException {
      // 顶层导航交接渲染器时由页面加载事件重新启动预览。
      _requestNavigationFrame();
    }
  }

  Future<void> _startPreview() async {
    if (_casting) return;
    final session = _pageSession;
    await _page('Page.startScreencast', {
      'format': 'jpeg',
      'quality': 84,
      'maxWidth': _largestViewport.width.toInt(),
      'maxHeight': _largestViewport.height.toInt(),
    });
    if (session == _pageSession) _casting = true;
  }

  static Size fittedViewport(Size size) {
    if (size.isEmpty) return const Size(1, 1);
    final scale = math.min(
      1.0,
      math.min(
        _largestViewport.width / size.width,
        _largestViewport.height / size.height,
      ),
    );
    return Size(
      math.max(1.0, (size.width * scale).roundToDouble()),
      math.max(1.0, (size.height * scale).roundToDouble()),
    );
  }

  Future<void> resize(Size size) {
    final next = fittedViewport(size);
    if (_awaitedViewport == next) return Future.value();
    if (_viewport == next && _awaitedViewport == null) return Future.value();
    _inputEpoch++;
    _awaitedViewport = next;
    pointer.value = null;
    return _run(() async {
      if (_awaitedViewport != next) return;
      try {
        if (ready) await _setViewport(next);
        _viewport = next;
        if (_visible && _awaitedViewport == next && ready) await _freshFrame();
      } catch (_) {
        if (_awaitedViewport == next) _awaitedViewport = null;
        rethrow;
      }
    });
  }

  Future<void> _freshFrame() async {
    final target = _pageSession, requested = _viewport;
    final document = _documentRevision;
    final response = await _page('Page.captureScreenshot', {
      'format': 'jpeg',
      'quality': 84,
      'fromSurface': true,
      'captureBeyondViewport': false,
    });
    if (_pageSession != target ||
        document != _documentRevision ||
        !_visible ||
        _viewport != requested ||
        (_awaitedViewport != null && _awaitedViewport != requested)) {
      return;
    }
    final encoded = response['data'];
    if (encoded is String &&
        encoded.isNotEmpty &&
        encoded.length <= 3 * 1024 * 1024) {
      final decoded = base64Decode(encoded);
      _awaitedViewport = null;
      _awaitingDocumentFrame = false;
      frames.value = decoded;
    }
  }

  Future<void> _setViewport(Size size) =>
      _page('Emulation.setDeviceMetricsOverride', {
        'width': size.width.toInt(),
        'height': size.height.toInt(),
        'deviceScaleFactor': 1,
        'mobile': false,
      });

  Future<void> _select(String id) async {
    final browser = _browser;
    if (browser == null || id == _target && ready) return;
    await browser.command('Target.activateTarget', {'targetId': id});
    if (!_tabs.containsKey(id)) return;
    final prior = _pageSession;
    _target = id;
    _clearPage();
    if (prior != null) await _detach(browser, prior);
    final attached = await browser.command('Target.attachToTarget', {
      'targetId': id,
      'flatten': true,
    });
    final session = attached['sessionId'];
    if (session is! String || session.isEmpty) {
      throw const OxBrowserException('浏览器标签未连接，请重试。');
    }
    if (_target != id || !browser.connected) return;
    _pageSession = session;
    try {
      await _page('Page.enable');
      await _setViewport(_viewport);
      if (_visible && _wantsPreview) await _primePreview();
      _pageReady = _pageSession == session;
    } on OxBrowserException {
      if (_pageSession == session) {
        _clearPage();
        _notify();
        await _detach(browser, session);
      }
      rethrow;
    }
    _notify();
  }

  Future<void> _detach(OxChromiumSession browser, String session) async {
    try {
      await browser.command('Target.detachFromTarget', {'sessionId': session});
    } on OxBrowserException {
      // 切换标签时，引擎可能已释放原调试会话。
    }
  }

  Future<void> _newTab() async {
    final response = await _browser!.command('Target.createTarget', {
      'url': 'about:blank',
    });
    final id = response['targetId'] as String;
    _tabs.putIfAbsent(id, () => (id: id, title: '', url: 'about:blank'));
    await _select(id);
  }

  Future<void> newTab() => _run(() async {
    _requireUser();
    await _newTab();
  });

  Future<void> selectTab(String id) => _run(() async {
    _requireUser();
    if (_tabs.containsKey(id)) await _select(id);
  });

  Future<void> closeTab(String id) => _run(() async {
    _requireUser();
    if (!_tabs.containsKey(id)) return;
    if (_tabs.length == 1) await _newTab();
    if (_target == id) {
      await _select(_tabs.keys.firstWhere((key) => key != id));
    }
    await _browser?.command('Target.closeTarget', {'targetId': id});
  });

  void _requireUser() {
    if (_browser == null || _agentControls) {
      throw const OxBrowserException('接管浏览器后可继续操作。');
    }
  }

  Future<void> openUrl(String text) => _run(() async {
    _requireUser();
    final trimmed = text.trim();
    await _navigate(trimmed.contains('://') ? trimmed : 'https://$trimmed');
  });

  Future<void> _navigate(String text) async {
    final url = Uri.tryParse(text.trim());
    if (url == null ||
        !const {'http', 'https'}.contains(url.scheme) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      throw const OxBrowserException('请输入有效的网页地址。');
    }
    final result = await _page('Page.navigate', {'url': url.toString()});
    _elements.clear();
    if (result['errorText'] != null) {
      throw const OxBrowserException('页面加载失败，请检查地址和网络。');
    }
  }

  Future<void> userHistory(int delta) => _run(() async {
    _requireUser();
    await _history(delta);
  });

  Future<void> _history(int delta, [void Function()? check]) async {
    final result = await _page('Page.getNavigationHistory');
    final index = result['currentIndex'];
    final entries = result['entries'];
    if (index is! int || entries is! List) return;
    final next = index + delta;
    if (next >= 0 && next < entries.length && entries[next] is Map) {
      check?.call();
      await _page('Page.navigateToHistoryEntry', {
        'entryId': entries[next]['id'],
      });
    }
  }

  Future<void> reload() => _run(() async {
    _requireUser();
    await _page(_loading ? 'Page.stopLoading' : 'Page.reload');
  });

  Future<void> _userInput(Future<void> Function(bool Function() current) send) {
    final epoch = _inputEpoch;
    final page = _pageSession;
    final lease = _lease;
    final visibleAtInput = inputFrameReady && !_agentControls;
    bool current() =>
        visibleAtInput &&
        inputFrameReady &&
        !_agentControls &&
        _inputEpoch == epoch &&
        _pageSession == page &&
        _lease == lease;
    return _run(() async {
      if (current()) await send(current);
    });
  }

  Future<void> userClick(Offset point) =>
      _userInput((current) => _click(point, current));

  Future<void> _click(Offset point, bool Function() checkCurrent) async {
    final session = _pageSession;
    if (!checkCurrent() || session == null) return;
    final params = {
      'x': point.dx,
      'y': point.dy,
      'button': 'left',
      'clickCount': 1,
    };
    await _page('Input.dispatchMouseEvent', {
      ...params,
      'type': 'mousePressed',
    });
    if (session == _pageSession) {
      var stillCurrent = false;
      try {
        stillCurrent = checkCurrent();
      } finally {
        await _page('Input.dispatchMouseEvent', {
          ...params,
          if (!stillCurrent) 'x': -1,
          if (!stillCurrent) 'y': -1,
          'type': 'mouseReleased',
        });
      }
    }
  }

  Future<void> userText(String text) => _userInput((_) async {
    if (text.isNotEmpty) await _page('Input.insertText', {'text': text});
  });

  Future<void> userKey(String key, int keyCode, {int modifiers = 0}) =>
      _userInput((_) async {
        final params = {
          'key': key,
          'windowsVirtualKeyCode': keyCode,
          'modifiers': modifiers,
        };
        await _page('Input.dispatchKeyEvent', {
          ...params,
          'type': 'rawKeyDown',
        });
        await _page('Input.dispatchKeyEvent', {...params, 'type': 'keyUp'});
      });

  Future<void> userScroll(Offset point, double dy) =>
      _userInput((_) => _scroll(point, dy));

  Future<void> _scroll(Offset point, double dy) =>
      _page('Input.dispatchMouseEvent', {
        'type': 'mouseWheel',
        'x': point.dx,
        'y': point.dy,
        'deltaX': 0,
        'deltaY': dy.clamp(-1400, 1400),
      });

  Future<Map<String, dynamic>> agentAction(
    OxToolContext owner,
    Map<String, dynamic> args,
    bool Function() checkCurrent,
  ) {
    final lease = _lease;
    bool allowed() =>
        checkCurrent() &&
        _scope == owner &&
        _agentControls &&
        _lease == lease &&
        ready;
    void require() {
      if (!allowed()) throw const OxBrowserException('请在当前对话中把浏览器交给 Agent。');
    }

    return _run(() async {
      require();
      final action = args['action'];
      switch (action) {
        case 'snapshot':
          _activity = '阅读网页';
          _notify();
          final result = await _readElements();
          require();
          return result;
        case 'navigate':
          final url = args['url'];
          if (url is! String) throw const OxBrowserException('请提供网页地址。');
          _activity = '打开网页';
          _notify();
          await _navigate(url);
        case 'back':
          _activity = '返回上一页';
          _notify();
          await _history(-1, require);
        case 'scroll':
          final amount = args['dy'];
          if (amount is! num || !amount.isFinite) {
            throw const OxBrowserException('请指定滚动距离。');
          }
          _activity = '滚动网页';
          _notify();
          await _scroll(_viewport.center(Offset.zero), amount.toDouble());
        case 'click' || 'type':
          final element = _elements[args['element']];
          if (args['snapshot'] != _snapshot || element == null) {
            throw const OxBrowserException('先读取当前页面，再使用本次返回的控件编号。');
          }
          _activity = action == 'click' ? '点击控件' : '填写内容';
          _notify();
          final snapshot = _snapshot;
          void requireElement() {
            require();
            if (_snapshot != snapshot) {
              throw const OxBrowserException('页面已变化，请重新读取。');
            }
          }
          final point = await _elementPoint(element, requireElement);
          pointer.value = point;
          if (action == 'click') {
            await _click(point, allowed);
          } else {
            final text = args['text'];
            if (text is! String ||
                text.isEmpty ||
                text.length > 8192 ||
                !const {
                  'textbox',
                  'searchbox',
                  'combobox',
                }.contains(element.role)) {
              throw const OxBrowserException('请选择文本输入控件并提供内容。');
            }
            await _page('DOM.focus', {'backendNodeId': element.backend});
            requireElement();
            await _page('Input.insertText', {'text': text});
          }
        default:
          throw const OxBrowserException('请选择浏览器工具支持的操作。');
      }
      require();
      return {
        'url': activeTab?.url,
        'title': activeTab?.title,
        'loading': loading,
      };
    });
  }

  Future<Map<String, dynamic>> _readElements() async {
    final response = await _page('Accessibility.getFullAXTree', {'depth': 24});
    _elements.clear();
    _snapshot++;
    final output = <Map<String, dynamic>>[];
    final nodes = response['nodes'];
    if (nodes is List) {
      for (final node in nodes.whereType<Map>()) {
        if (output.length >= 180) break;
        if (node['ignored'] == true) continue;
        final role = _axText(node['role']);
        final name = _axText(node['name']).trim();
        final backend = node['backendDOMNodeId'];
        if (name.isEmpty ||
            const {'InlineTextBox', 'none', 'generic'}.contains(role)) {
          continue;
        }
        final index = output.length + 1;
        final actionable =
            backend is int &&
            const {
              'link',
              'button',
              'tab',
              'textbox',
              'searchbox',
              'combobox',
              'checkbox',
              'radio',
              'menuitem',
              'option',
              'switch',
            }.contains(role);
        if (actionable) {
          _elements[index] = (backend: backend, role: role, name: name);
        }
        output.add({
          if (actionable) 'element': index,
          'role': role,
          'name': name.length > 240 ? '${name.substring(0, 240)}…' : name,
        });
      }
    }
    return {
      'url': activeTab?.url,
      'title': activeTab?.title,
      'snapshot': _snapshot,
      'nodes': output,
    };
  }

  String _axText(Object? value) =>
      value is Map && value['value'] is String ? value['value'] as String : '';

  Future<Offset> _elementPoint(
    _BrowserElement element,
    void Function() require,
  ) async {
    final ref = {'backendNodeId': element.backend};
    final response = await _page('Accessibility.getPartialAXTree', {
      ...ref,
      'fetchRelatives': false,
    });
    final nodes = response['nodes'];
    final node = nodes is List ? nodes.whereType<Map>().firstOrNull : null;
    if (node == null ||
        node['ignored'] == true ||
        _axText(node['role']) != element.role ||
        _axText(node['name']).trim() != element.name) {
      throw const OxBrowserException('控件已变化，请重新读取页面。');
    }
    final description = (await _page('DOM.describeNode', ref))['node'];
    final attributes = description is Map ? description['attributes'] : null;
    if (attributes is List) {
      for (var i = 0; i + 1 < attributes.length; i += 2) {
        if (attributes[i] == 'type' &&
            const {'password', 'file'}.contains(attributes[i + 1])) {
          throw const OxBrowserException('请接管浏览器填写此控件。');
        }
      }
    }
    require();
    await _page('DOM.scrollIntoViewIfNeeded', ref);
    final quads = (await _page('DOM.getContentQuads', ref))['quads'];
    final corners = quads is List ? quads.whereType<List>().firstOrNull : null;
    if (corners == null ||
        corners.length != 8 ||
        !corners.every((v) => v is num && v.isFinite)) {
      throw const OxBrowserException('控件当前不可见。');
    }
    final point = Offset(
      (corners[0] + corners[2] + corners[4] + corners[6]) / 4,
      (corners[1] + corners[3] + corners[5] + corners[7]) / 4,
    );
    require();
    final resolved = await _page('DOM.resolveNode', ref);
    final object = resolved['object'];
    final objectId = object is Map ? object['objectId'] : null;
    if (objectId is! String) throw const OxBrowserException('控件已离开页面。');
    try {
      final hit = await _page('Runtime.callFunctionOn', {
        'objectId': objectId,
        'functionDeclaration': '''function(x, y) {
          const root = this.getRootNode();
          const hit = root.elementFromPoint(x, y);
          return this.isConnected && !this.matches(':disabled,[aria-disabled="true"]')
              && hit !== null && (hit === this || this.contains(hit));
        }''',
        'arguments': [
          {'value': point.dx},
          {'value': point.dy},
        ],
        'returnByValue': true,
      });
      if (hit['result'] is! Map || hit['result']['value'] != true) {
        throw const OxBrowserException('控件已被遮挡或不可操作，请重新读取页面。');
      }
    } finally {
      await _page('Runtime.releaseObject', {'objectId': objectId});
    }
    require();
    return point;
  }

  Future<void> close() {
    if (_shutdown case final shutdown?) return shutdown;
    _releaseControl();
    return _run(_close);
  }

  Future<void> shutdown() {
    if (_shutdown case final shutdown?) return shutdown;
    final browser = _browser;
    final completed = _shutdown = _turn.then((_) => _close());
    _releaseControl();
    // 先关闭连接以结束正在等待的页面操作，再等待串行队列回收引擎。
    if (browser != null) _ignore(browser.close());
    return completed;
  }

  void _releaseControl() {
    _inputEpoch++;
    _wantsPreview = false;
    _scope = null;
    setAgentControl(false);
  }

  Future<void> _close() async {
    final browser = _browser;
    _browser = null;
    _scope = null;
    _pageSession = _target = null;
    _pageReady = false;
    _resetDocument();
    _tabs.clear();
    _elements.clear();
    _visible = _loading = false;
    _awaitedViewport = null;
    setAgentControl(false);
    await _events?.cancel();
    _events = null;
    if (!_disposed) {
      frames.value = null;
      pointer.value = null;
      _notify();
    }
    await browser?.close();
  }

  @override
  void dispose() {
    setAgentControl(false);
    _disposed = true;
    _ignore(
      shutdown().whenComplete(() {
        frames.dispose();
        pointer.dispose();
      }),
    );
    super.dispose();
  }
}
