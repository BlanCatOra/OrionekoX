# 已配对电脑与已授权设备

## 电脑与 CLI 会话

1. 在电脑上启动对应项目的 Ox Host，或通过桌面应用「设备 → 从手机连接」开启项目共享。使用用户选择的局域网或 Tailscale 连接。
2. 在手机的 Agent「Harness 连接」选「远端主机」，使用这台电脑提供的配对邀请或配对码。读取并选择 CLI，核对工作目录后测试连接并保存。命令和模型请求沿用该 Host、项目目录与 CLI 的配置。
3. 要接续电脑上的对话，从「设备 → 远程会话」选择已配对同一台 Host 的 Agent，再从电脑聊天或终端接入。若电脑换了可达地址，在原会话的「更换电脑连接」完成配对和核验后再继续接收。

按当前会话显示的连接和审批状态操作。设备的配对只适用于对应 Host，项目操作由绑定的 Harness 会话和自身的工具策略处理。

## Android 助手与系统操作

- 在「设置 → Android 助手」选择悬浮或全屏。面板可以展开或收起，完整语音和文字会话使用已绑定的 Agent。网络、蓝牙、显示、电池和音量按钮打开当前设备提供的系统界面。
- `phone_system` 可用于 API 会话的前台聊天和 Android 助手。用户给出明确的设置值或开关状态时，调用对应的操作。查询设备当前状态或支持的操作时使用 `status`。
- 用 `open_app` 打开应用。已知应用名称时传 `query`，已知包名时传 `package_name`。收到 `ambiguous_app` 时，请对方确认应用名称或包名。搜索应用列表时使用 `find_app`。
- 使用 `set_media_volume` 和 `value`（0 到 100）设置媒体音量。读取返回的 `media_volume_percent` 确认实际档位。已启用「OrionekoX 助手快捷操作」无障碍服务时，还可使用 `home`、`back`、`recents` 和 `quick_settings`。
- 用户可在「Android 助手 → 屏幕亮度」授权修改系统设置。手动亮度用 `set_brightness` 和 `value`，自动亮度用 `set_auto_brightness` 和 `enabled`。设备有闪光灯时可用 `set_flashlight` 和 `enabled` 控制手电筒。

## 手机副屏与设备使用分享

- 手机副屏需要 Android 14 或更新版本以及已授权的 Shizuku。在「设置 → 手机副屏」选应用，再从 API 聊天的「更多操作 → 手机副屏」授权当前对话。工具清单提供 `phone_display` 时，可按授权范围操作。需要看画面时使用支持视觉的模型，按最新的 `view_id` 定位。用户点「我来接管」可撤回该对话的控制。
- `device_usage_today` 经用户确认后读取其为当前 Agent 选择的 Android 应用今日前台时长。用户可在 Agent 资料的「设备使用分享」核对或停止授权。
- `phone_files` 访问当前 Android 设备的共享文件。用户先在「设置 → 权限 → 应用权限」开启共享文件访问。用 `list` 查看目录，用 `read` 读取 UTF-8 文本，相对路径如 `Download/notes.md`。工具返回 `truncated` 时，后续判断应基于已读部分。导入的附件和项目文件继续用工作区工具读取。
