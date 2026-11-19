import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class MotionSettingsPage extends StatefulWidget {
  const MotionSettingsPage({super.key, this.providers});

  /// 全局状态容器；传入后动效配置写回真实状态。
  final OxAppProviders? providers;

  @override
  State<MotionSettingsPage> createState() => _MotionSettingsPageState();
}

class _MotionSettingsPageState extends State<MotionSettingsPage> {
  /// 本地演示配置：仅在没有 providers 时使用。
  OxMotionConfig _demo = const OxMotionConfig();

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 当前动效配置：有 providers 时读真实状态。
  OxMotionConfig get _config =>
      widget.providers?.motion ?? _demo;

  bool get _enabled => _config.enabled;
  bool get _reduceMotion => _config.reduceMotion;
  double get _durationScale => _config.durationScale;

  /// 写入新配置：有 providers 时写回全局状态。
  void _apply(OxMotionConfig next) {
    final providers = widget.providers;
    if (providers != null) {
      providers.updateMotion(next);
      return;
    }
    setState(() => _demo = next);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);

    return OxPageScaffold(
      title: '动效设置',
      subtitle: _reduceMotion ? '已启用减弱动态' : '标准微动效',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '界面过渡动画',
                subtitle: '页面切换与列表入场',
                trailing: OxSwitch(
                  value: _enabled,
                  semanticLabel: '界面过渡动画',
                  onChanged: (v) => _apply(_config.copyWith(enabled: v)),
                ),
              ),
              OxListTile(
                title: '减弱动态效果',
                subtitle: '将位移与淡入降为零延迟',
                showDivider: false,
                trailing: OxSwitch(
                  value: _reduceMotion,
                  semanticLabel: '减弱动态效果',
                  onChanged: (v) =>
                      _apply(_config.copyWith(reduceMotion: v)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '时长倍率：${_durationScale.toStringAsFixed(1)}x',
                style: t.typography.label,
              ),
              Slider(
                value: _durationScale,
                min: 0.5,
                max: 2.0,
                divisions: 6,
                activeColor: t.colors.accent,
                onChanged: (v) =>
                    _apply(_config.copyWith(durationScale: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
