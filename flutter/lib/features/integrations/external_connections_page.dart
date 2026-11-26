import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 外部连接。
///
/// 展示本应用记录的无线调试配对状态。状态只来自本应用自己的记录：
/// 用户在系统设置里取消配对时应用不会知道，界面必须说明这一点。
/// 未传 providers 时保留原有演示条目。
class ExternalConnectionsPage extends StatefulWidget {
  const ExternalConnectionsPage({super.key, this.providers});

  /// 共享状态；传入后读真实配对记录。
  final OxAppProviders? providers;

  @override
  State<ExternalConnectionsPage> createState() =>
      _ExternalConnectionsPageState();
}

class _ExternalConnectionsPageState extends State<ExternalConnectionsPage> {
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

  OxBadgeTone _tone(OxWirelessState s) {
    switch (s) {
      case OxWirelessState.connected:
        return OxBadgeTone.success;
      case OxWirelessState.paired:
        return OxBadgeTone.accent;
      case OxWirelessState.off:
        return OxBadgeTone.warning;
      case OxWirelessState.notPaired:
      case OxWirelessState.unverified:
        return OxBadgeTone.neutral;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = widget.providers;
    final hasLive = providers != null;
    final record = providers?.wirelessPairing ??
        const OxWirelessPairingRecord();

    return OxPageScaffold(
      title: '外部连接',
      subtitle: hasLive ? '本应用记录的配对状态' : '局域网主机与设备配对',
      children: [
        Text(
          '无线调试与局域网连接',
          style: t.typography.label.copyWith(
            fontSize: t.typography.sp(12.5, max: 17.2),
            fontWeight: FontWeight.w600,
            color: c.contentSecondary,
          ),
        ),
        SizedBox(height: sp.xs),
        if (!hasLive)
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              leading: Icon(
                Icons.wifi_tethering_rounded,
                size: 20,
                color: c.statusSuccess,
              ),
              title: 'home-server.local:8080',
              subtitle: '已配对 · mTLS 校验通过（演示数据）',
              showDivider: false,
              trailing: const OxBadge(
                label: '已连接',
                tone: OxBadgeTone.success,
              ),
            ),
          )
        else ...[
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              leading: Icon(
                Icons.wifi_tethering_rounded,
                size: 20,
                color: record.hasTarget ? c.accent : c.contentSecondary,
              ),
              title: record.hasTarget ? record.target : '尚未配对',
              subtitle: record.note,
              showDivider: false,
              trailing: OxBadge(
                label: record.state.label,
                tone: _tone(record.state),
              ),
            ),
          ),
          SizedBox(height: sp.md),
          OxCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 19,
                    color: c.contentSecondary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('状态来源', style: t.typography.cardTitle),
                      SizedBox(height: sp.xxs),
                      Text(
                        '配对回执保存在本机。可在系统的「无线调试」中查看或撤销已配对的设备。',
                        style: t.typography.bodyMuted,
                      ),
                      if (record.hasTarget) ...[
                        SizedBox(height: sp.sm),
                        OxButton(
                          label: record.hasVerifiedPairing ? '清除配对记录' : '清除地址记录',
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: () => providers.clearWirelessPairing(),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
