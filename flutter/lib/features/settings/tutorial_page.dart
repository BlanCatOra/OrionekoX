import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

const oxTutorialAppUrl = 'orionekox://settings/guide';
const oxTutorialWebUrl =
    'https://github.com/BlanCatOra/OrionekoX/blob/main/docs/getting-started.md';

Future<void> copyOxTutorialAddress(BuildContext context) async {
  final address = OxSystemAssistant.isAndroid
      ? oxTutorialAppUrl
      : oxTutorialWebUrl;
  await Clipboard.setData(ClipboardData(text: address));
  if (context.mounted) OxToast.show(context, '已复制教程地址');
}

Future<void> openOxHelpLink(BuildContext context, String address) async {
  try {
    if (await launchUrl(
      Uri.parse(address),
      mode: LaunchMode.externalApplication,
    )) {
      return;
    }
  } on Exception {
    // 缺少外部浏览器时提供可复制的地址。
  }
  if (!context.mounted) return;
  await Clipboard.setData(ClipboardData(text: address));
  if (context.mounted) OxToast.show(context, '已复制地址');
}

class OxTutorialPage extends StatelessWidget {
  const OxTutorialPage({super.key, this.openSettings});

  final ValueChanged<OxSubRouteId>? openSettings;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final android = OxSystemAssistant.isAndroid;
    final lessons = [
      for (final lesson in _lessons)
        if (android || lesson.route != OxSubRouteId.phoneDisplay)
          !android && lesson.route == OxSubRouteId.systemAssistant
              ? _voiceLesson
              : lesson,
      if (OxDesktopBrowser.supported) _desktopLesson,
    ];
    return OxPageScaffold(
      title: '使用教程',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.verified_outlined,
                  color: t.colors.accentInk,
                ),
                title: '开源与法律声明',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  OxSwipeBackRoute<void>(
                    builder: (_) => const OxPageScaffold(
                      title: '开源与法律声明',
                      children: [OxLegalNotice()],
                    ),
                  ),
                ),
              ),
              for (final (index, lesson) in lessons.indexed)
                OxListTile(
                  leading: Icon(lesson.icon, color: t.colors.accentInk),
                  title: lesson.title,
                  showChevron: true,
                  showDivider: index + 1 < lessons.length,
                  onTap: () => Navigator.of(context).push(
                    OxSwipeBackRoute<void>(
                      builder: (_) => _LessonPage(
                        lesson: lesson,
                        openSettings: openSettings,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: const Icon(Icons.link_rounded),
                title: '复制教程地址',
                onTap: () => copyOxTutorialAddress(context),
              ),
              OxListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: '在 GitHub 阅读',
                showDivider: false,
                onTap: () => openOxHelpLink(context, oxTutorialWebUrl),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class OxLegalNotice extends StatelessWidget {
  const OxLegalNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OxListTile(
            title: '开源许可',
            subtitle: 'AGPL-3.0-or-later',
            horizontalPadding: 0,
            showDivider: false,
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              OxSwipeBackRoute<void>(
                builder: (_) => const _ProjectLicensePage(),
              ),
            ),
          ),
          Divider(color: t.colors.borderSubtle),
          SizedBox(height: t.spacing.sm),
          Text('免责声明', style: t.typography.sectionTitle),
          SizedBox(height: t.spacing.xs),
          Text('软件按现状提供。担保与责任条款见开源许可第 15、16 节。', style: t.typography.body),
          SizedBox(height: t.spacing.md),
          Text('发送消息', style: t.typography.sectionTitle),
          SizedBox(height: t.spacing.xs),
          Text(
            '所选 Provider 或 Host 会收到消息、附件和本轮使用的上下文。'
            '你可以在会话设置中调整记忆范围。',
            style: t.typography.body,
          ),
        ],
      ),
    );
  }
}

class _ProjectLicensePage extends StatelessWidget {
  const _ProjectLicensePage();

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: '开源许可',
      children: [
        FutureBuilder<String>(
          future: DefaultAssetBundle.of(context).loadString('LICENSE'),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text('许可文件读取失败。', style: t.typography.body);
            }
            if (snapshot.data case final license?) {
              final paragraphs = LicenseEntryWithLineBreaks(const [
                'OrionekoX',
              ], license).paragraphs;
              return SelectableText(
                paragraphs.map((paragraph) => paragraph.text).join('\n\n'),
                style: t.typography.body,
              );
            }
            return Text('正在读取许可', style: t.typography.body);
          },
        ),
      ],
    );
  }
}

typedef _GuideStep = ({IconData icon, String action, String detail});

class _Lesson {
  const _Lesson(
    this.title,
    this.icon,
    this.steps, {
    this.route,
    this.openLabel,
    this.figure,
  });

  final String title;
  final IconData icon;
  final List<_GuideStep> steps;
  final OxSubRouteId? route;
  final String? openLabel;
  final String? figure;
}

const _recordVoice = (
  icon: Icons.record_voice_over_outlined,
  action: '语音对话',
  detail: '在聊天右上角打开更多操作，进入语音对话并点开始录音。可在语音档案中选择转写和朗读服务。',
);

const _voiceLesson = _Lesson('语音对话', Icons.mic_none_rounded, [_recordVoice]);

const _desktopLesson = _Lesson('浏览器与窗口共享', Icons.desktop_windows_outlined, [
  (
    icon: Icons.language_outlined,
    action: '打开浏览器',
    detail: '在聊天的「更多操作」中打开浏览器，输入网址并回车。浏览器与聊天同屏时，可以拖动分隔线。',
  ),
  (
    icon: Icons.touch_app_outlined,
    action: '交给 Agent',
    detail: '在支持工具的 API 对话里，点「交给 Agent」就能让它操作当前网页。点「我来接管」继续手动操作。',
  ),
  (
    icon: Icons.select_all_rounded,
    action: '共享应用窗口',
    detail: '从聊天的「更多操作」选择共享窗口。选中应用后，Agent 可以读取该窗口的控件。通过聊天顶部的共享状态可停止。',
  ),
]);

const _lessons = <_Lesson>[
  _Lesson(
    '手机副屏',
    Icons.picture_in_picture_alt_outlined,
    [
      (
        icon: Icons.smartphone_rounded,
        action: '打开应用',
        detail: '启动 Shizuku，在手机副屏页授权后选择应用。副屏沿用本机应用的账号和数据。',
      ),
      (
        icon: Icons.touch_app_outlined,
        action: '授权当前对话',
        detail: '从 API 聊天的「更多操作」打开手机副屏并授权。回到同一对话后，Agent 可读取画面并操作。',
      ),
      (
        icon: Icons.pan_tool_alt_outlined,
        action: '我来接管',
        detail: '聊天里的「停止生成」会结束本轮副屏操作。需要手动操作时，在副屏页或通知中点「我来接管」。',
      ),
    ],
    route: OxSubRouteId.phoneDisplay,
    openLabel: '打开手机副屏',
  ),
  _Lesson('陪伴', Icons.touch_app_outlined, [
    (
      icon: Icons.add_rounded,
      action: '选一个形象',
      detail: '在应用页添加「陪伴」即可打开全屏形象。通过右上角的陪伴设置选择其他形象或自己的图片。',
    ),
    (
      icon: Icons.touch_app_outlined,
      action: '和角色互动',
      detail: '点按、长按或轻抚形象。想让 Agent 收到动作时，在设置里选好 Agent，打开「发送互动」。',
    ),
    (
      icon: Icons.forum_outlined,
      action: '接着聊天',
      detail: '收到回复后点「查看对话」。更换 Agent 时，可以在会话列表里找回之前的对话。',
    ),
  ]),
  _Lesson(
    '权限与授权',
    Icons.shield_outlined,
    [
      (
        icon: Icons.notifications_none_rounded,
        action: '通知与麦克风',
        detail: '在通知设置申请后台回复通知。第一次开始录音时，系统会询问麦克风权限。',
      ),
      (
        icon: Icons.tune_rounded,
        action: '工具等级',
        detail: '只读关闭文件写入、联网工具和命令执行。工作区内完全开放工作区写入和联网工具。完全档再开放命令执行。自定义档按所选能力运行。',
      ),
      (
        icon: Icons.fact_check_outlined,
        action: '逐次审批',
        detail: '在对话的工具卡核对输入与操作范围。CLI 自身的权限由对应的 Harness 和宿主设置管理。',
      ),
    ],
    route: OxSubRouteId.permissions,
    openLabel: '打开权限设置',
    figure: 'assets/tutorial/android-permissions.png',
  ),
  _Lesson(
    '连接模型',
    Icons.hub_outlined,
    [
      (
        icon: Icons.key_rounded,
        action: 'API Key',
        detail: '在 Provider 添加服务，填写协议、Base URL 和 API Key。测试连接、选择模型，再保存。',
      ),
      (
        icon: Icons.terminal_rounded,
        action: 'Ox Linux',
        detail: 'Linux 桌面使用已安装的 CLI。Android 在 Ubuntu 容器安装 CLI，再到当前 Agent 的 Harness 连接里选用。',
      ),
      (
        icon: Icons.devices_rounded,
        action: '设备',
        detail: '让另一台设备的 Ox Host 生成配对码。在 Harness 连接选择远端主机，配对后选择工作目录和模型。',
      ),
    ],
    route: OxSubRouteId.providers,
    openLabel: '打开 Provider',
    figure: 'assets/tutorial/android-model-entry.png',
  ),
  _Lesson(
    '人物资料与工作区',
    Icons.badge_outlined,
    [
      (
        icon: Icons.person_outline_rounded,
        action: '个人资料',
        detail: '点设置顶部的头像修改昵称和头像。在「设置 → 系统 → 心理测评」打开量表。',
      ),
      (
        icon: Icons.psychology_outlined,
        action: 'Agent',
        detail: '在设置的 Agent 中选择要使用的角色，修改名称、人设和模型。高级提示词配置支持按模型和场景切换。',
      ),
      (
        icon: Icons.folder_open_outlined,
        action: '工作区',
        detail: '在工作区新建或导入文档。使用 CLI 时，在该 Agent 的 Harness 连接中设置实际运行目录。',
      ),
      (
        icon: Icons.shield_outlined,
        action: '默认权限等级',
        detail: '在权限选择默认工具等级。在对话中点开待审批的工具卡，核对操作后作出选择。',
      ),
    ],
    route: OxSubRouteId.agentWorkspace,
    openLabel: '打开 Agent',
    figure: 'assets/tutorial/android-profile-workspace.png',
  ),
  _Lesson('对话与附件', Icons.chat_bubble_outline_rounded, [
    (
      icon: Icons.edit_note_rounded,
      action: '选择 Agent',
      detail: '点左上角 OrionekoX 打开导航，从会话列表新建一段对话并选择 Agent。',
    ),
    (
      icon: Icons.add_circle_outline_rounded,
      action: '添加内容',
      detail: '点输入区加号选附件，核对草稿后发送。已发送的图片可以点开全屏。',
    ),
    (
      icon: Icons.manage_search_rounded,
      action: '回看结果',
      detail: '在顶部更多操作查找聊天记录。展开工具卡查看结果，或打开消息详情核对本轮来源。',
    ),
  ]),
  _Lesson(
    '终端与工具',
    Icons.terminal_rounded,
    [
      (
        icon: Icons.open_in_new_rounded,
        action: '打开终端',
        detail: '从导航进入终端，点击终端画面唤起键盘。在终端设置中安装 Ubuntu，输入 ubuntu 进入，exit 返回。也可用 ubuntu pwd 执行单条命令。',
      ),
      (
        icon: Icons.history_rounded,
        action: '接续原会话',
        detail: '配置本机 CLI 的 Agent 后，用聊天的更多操作浏览同一工作目录下的 CLI 会话。',
      ),
      (
        icon: Icons.extension_outlined,
        action: '安装工具',
        detail: '在设置的工具与 MCP 中配置 MCP、Skills 或预览 Operit 工具包，选择交给对应的 Agent 使用。',
      ),
    ],
    route: OxSubRouteId.toolChain,
    openLabel: '打开工具与 MCP',
  ),
  _Lesson(
    '记忆与人设',
    Icons.auto_stories_outlined,
    [
      (
        icon: Icons.bookmarks_outlined,
        action: '查阅记忆',
        detail: '从记忆页选择 Agent，查找相关记忆并打开来源消息。可编辑正文或暂停后续召回。',
      ),
      (
        icon: Icons.rule_rounded,
        action: '预览提示词',
        detail: '在 Agent 的人设与资料里预览系统提示词。导入新的配置后，先核对匹配结果，再保存生效。',
      ),
    ],
    route: OxSubRouteId.memoryWorkbench,
    openLabel: '打开记忆系统',
  ),
  _Lesson(
    '跨端续聊',
    Icons.devices_outlined,
    [
      (
        icon: Icons.qr_code_rounded,
        action: '配对设备',
        detail: '在同一网络或 Tailnet 内连接可信的 Ox Host。配对后可在设备页管理该连接。',
      ),
      (
        icon: Icons.mobile_friendly_rounded,
        action: '接收对话',
        detail: '桌面聊天点「在手机上继续」，手机在设备的远程会话里选择共享对话。',
      ),
    ],
    route: OxSubRouteId.crossPlatform,
    openLabel: '打开设备',
  ),
  _Lesson(
    '语音与助手',
    Icons.mic_none_rounded,
    [
      _recordVoice,
      (
        icon: Icons.assistant_outlined,
        action: 'Android 助手',
        detail: '在设置中打开 Android 助手，选择 Agent 和会话，再点「设为默认助手」。系统的按键或手势可以打开助手面板。',
      ),
      (
        icon: Icons.rule_outlined,
        action: '预设系统操作审批',
        detail: '在 Android 助手中打开「系统操作审批」。把「媒体音量」设为「自动执行」后，可以说「把音量调到四成」。',
      ),
    ],
    route: OxSubRouteId.systemAssistant,
    openLabel: '打开 Android 助手',
  ),
  _Lesson(
    '外观与备份',
    Icons.palette_outlined,
    [
      (
        icon: Icons.wallpaper_rounded,
        action: '调整外观',
        detail: '在外观与主题更换壁纸和字号。导入主题后对照已保存样式，确认后再应用。',
      ),
      (
        icon: Icons.inventory_2_outlined,
        action: '备份迁移',
        detail: '在数据、备份与隐私中选择要导出的内容。恢复文件前先核对记录和预览。',
      ),
    ],
    route: OxSubRouteId.dataSecurityHub,
    openLabel: '打开数据与备份',
  ),
];

class _LessonPage extends StatelessWidget {
  const _LessonPage({required this.lesson, this.openSettings});

  final _Lesson lesson;
  final ValueChanged<OxSubRouteId>? openSettings;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: lesson.title,
      children: [
        OxCard(
          child: Column(
            children: [
              for (final (index, step) in lesson.steps.indexed) ...[
                if (index != 0)
                  Divider(height: t.spacing.lg, color: t.colors.borderSubtle),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t.colors.surfaceTinted,
                          borderRadius: t.radius.controlBorderRadius,
                        ),
                        child: Icon(
                          step.icon,
                          color: t.colors.accentInk,
                          size: 23,
                        ),
                      ),
                    ),
                    SizedBox(width: t.spacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(step.action, style: t.typography.cardTitle),
                          SizedBox(height: t.spacing.xs),
                          Text(step.detail, style: t.typography.body),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (lesson.figure case final image?) ...[
          SizedBox(height: t.spacing.md),
          OxExpandableImage(
            title: '${lesson.title} · Android 界面',
            imageProvider: AssetImage(image),
            insetFullscreenImage: true,
            thumbnailBuilder: (context) => ClipRRect(
              borderRadius: t.radius.controlBorderRadius,
              child: SizedBox(
                height: 186,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      image,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -0.37),
                    ),
                    PositionedDirectional(
                      end: t.spacing.sm,
                      top: t.spacing.sm,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: t.colors.surfaceElevated,
                          borderRadius: t.radius.controlBorderRadius,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(t.spacing.xs),
                          child: Icon(
                            Icons.open_in_full_rounded,
                            color: t.colors.contentPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (lesson.route case final route?
            when openSettings != null &&
                (route != OxSubRouteId.systemAssistant ||
                    OxSystemAssistant.isAndroid)) ...[
          SizedBox(height: t.spacing.md),
          OxButton(
            label: lesson.openLabel!,
            expanded: true,
            onPressed: () {
              Navigator.of(context).pop();
              openSettings!(route);
            },
          ),
        ],
      ],
    );
  }
}
