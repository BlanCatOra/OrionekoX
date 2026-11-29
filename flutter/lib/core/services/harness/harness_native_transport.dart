part of 'harness_transport.dart';

extension OxNativeSessionTransport on OxHarnessTransport {
  Future<Map<String, dynamic>> nativeSessionRequest(
    OxHarnessConnectionConfig config,
    String action,
    Map<String, String> fields, {
    required OxHarnessCall call,
  }) async {
    if (!config.isConfigured ||
        !oxBrowsableNativeClis.containsKey(config.harness) ||
        (!config.usesManagedHost &&
            config.authHeaders().values.every(
              (value) => value.trim().isEmpty,
            ))) {
      throw OxHarnessException('请选择本机 CLI 或已配置鉴权的远端 CLI。');
    }
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/backends/${config.harness}/native-sessions/$action',
        'POST',
        requestReadTimeout,
        // Linux Host 按项目启动，Ubuntu Host 则由多个项目共用。
        body: {
          ...fields,
          'cwd': config.usesDesktop ? '' : fields['cwd'] ?? config.cwd,
        },
        call: call,
        followRedirects: false,
      );
      final raw = await _readAll(
        response,
        requestReadTimeout,
        call: call,
        strict: true,
        maxBytes: action == 'preview' ? 7 * 1024 * 1024 : 128 * 1024,
      );
      if (response.statusCode == 401) {
        throw OxHarnessException(
          config.usesContainer ? 'Ubuntu 桥接拒绝访问，请重试。' : '主机拒绝访问，请检查设备凭据。',
        );
      }
      if (response.statusCode == 404 || response.statusCode == 405) {
        throw OxHarnessException(
          config.usesContainer
              ? 'Ubuntu 桥接缺少 CLI 会话浏览功能，请更新 OrionekoX。'
              : '当前主机缺少 CLI 会话浏览功能，请更新 Ox Host。',
        );
      }
      final data = jsonDecode(raw);
      if (response.statusCode == 200 &&
          data is Map<String, dynamic> &&
          data['ok'] == true) {
        return data;
      }
      throw OxHarnessException(
        oxNativeSessionNotice(data is Map ? data['code'] : null, config),
      );
    } on FormatException {
      throw OxHarnessException('主机返回的 CLI 会话数据无效。');
    } on TimeoutException {
      throw OxHarnessException('CLI 响应超时，请重试。');
    } on IOException {
      call.throwIfCancelled();
      throw OxHarnessException(
        config.usesContainer ? '暂时无法连接 Ubuntu 桥接，请重试。' : '暂时无法连接电脑，请检查主机连接。',
      );
    } finally {
      client.close(force: true);
    }
  }
}

String oxNativeSessionNotice(Object? code, OxHarnessConnectionConfig config) {
  final cli = oxBrowsableNativeClis[config.harness] ?? config.harness;
  final ubuntu = config.usesContainer;
  return switch (code) {
    'native_login_required' ||
    'login_required' => ubuntu ? '请先在 Ubuntu 终端登录 $cli。' : '请先在电脑登录 $cli。',
    'native_not_installed' ||
    'not_installed' => ubuntu ? 'Ubuntu 尚未安装 $cli。' : '电脑尚未安装 $cli。',
    'native_workspace_denied' || 'native_workspace_invalid' => '主机未允许访问这个工作目录。',
    'native_selection_expired' ||
    'native_selection_changed' ||
    'native_preview_changed' => 'CLI 会话已更新，请重新选择并预览。',
    'native_settings_changed' => 'CLI 会话的模型或运行设置已更改，请重新预览。',
    'native_already_bound' => '这条 CLI 会话已经关联其他 Host 会话。',
    'native_store_unavailable' => '主机暂时无法保存会话，请重试。',
    'native_busy' => ubuntu ? 'Ubuntu 中的 CLI 正在处理会话，请稍后重试。' : '电脑正在处理会话，请稍后重试。',
    'native_terminal_active' => 'Claude Code 仍打开着这条会话。请在终端退出会话后重试。',
    'native_state_unavailable' => '暂时无法核对 Claude Code 的会话占用状态，请在终端核对后重试。',
    'native_terminal_command' => '请在 Claude Code 终端执行这条命令。',
    'native_result_unverified' => 'Claude Code 未能确认本轮结果已保存到原会话，请在终端核对。',
    'native_read_only' => '当前 CLI 可阅读或导入聊天副本。',
    'sdk_required' || 'native_sdk_required' =>
      ubuntu
          ? '请在 Ubuntu 桥接使用的 Python 环境安装或更新 claude-agent-sdk。'
          : '请在运行 Ox Host 的 Python 环境安装或更新 claude-agent-sdk。',
    'native_history_unverified' => '这条会话的导出内容与消息记录无法核对。',
    'native_history_empty' => '这条 CLI 会话还没有可读取的消息。',
    'native_history_limit' || 'native_list_limit' => '会话记录超出主机可读取的范围。',
    'native_timeout' => 'CLI 响应超时，请重试。',
    'native_unsupported' ||
    'unsupported' ||
    'native_unverified_scope' ||
    'unverified_scope' => '当前 CLI 无法按工作目录提供会话。',
    _ => '无法读取 CLI 会话，请重试。',
  };
}

String? _claudeSessionNotice(String raw, OxHarnessConnectionConfig config) {
  if (config.harness != 'claude') return null;
  try {
    final data = jsonDecode(raw);
    final code = data is Map ? data['code'] : null;
    return switch (code) {
      'native_terminal_active' ||
      'native_state_unavailable' ||
      'native_terminal_command' ||
      'native_result_unverified' ||
      'native_selection_changed' ||
      'native_read_only' => oxNativeSessionNotice(code, config),
      _ => null,
    };
  } on FormatException {
    return null;
  }
}
