import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

import 'app/ox_providers.dart';
import 'app/ox_router.dart';
import 'app/ox_shell.dart';
import 'features/home_shell/variant_switcher.dart';

void main() {
  // Impeller 在 Linux OpenGL 桌面后端下，BackdropFilter 会吞掉其后内容层。
  // 桌面预览关闭玻璃，Android 保持启用；真机验证后重新评估。
  if (Platform.isLinux) {
    oxGlassEnabled = false;
  }
  runApp(const OxApp());
}

/// 应用根节点。
///
/// 默认进入 OxShell：五个主标签、二级路由栈、深链解析与宽屏侧栏。
/// 传入 `--dart-define=OX_START=variants` 直接进入首页四版本画廊，
/// 用于视觉比对，不参与正常启动路径。
class OxApp extends StatefulWidget {
  const OxApp({super.key});

  static const String startMode =
      String.fromEnvironment('OX_START', defaultValue: 'shell');

  @override
  State<OxApp> createState() => _OxAppState();
}

class _OxAppState extends State<OxApp> {
  late final OxRouter _router;
  late final OxAppProviders _providers;

  @override
  void initState() {
    super.initState();
    _router = OxRouter();
    _providers = OxAppProviders();
  }

  @override
  void dispose() {
    _router.dispose();
    _providers.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final startInShell = OxApp.startMode != 'variants';

    return MaterialApp(
      title: 'OrionekoX',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFD97757),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      // 各变体页面用 InkWell 做点击反馈，需要 Material 祖先。
      home: Material(
        type: MaterialType.transparency,
        child: startInShell
            ? OxShell(router: _router, providers: _providers)
            : const HomeVariantSwitcher(),
      ),
    );
  }
}
