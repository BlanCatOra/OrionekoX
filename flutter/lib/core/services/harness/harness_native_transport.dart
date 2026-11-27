part of 'harness_transport.dart';

extension OxNativeSessionTransport on OxHarnessTransport {
  Future<Map<String, dynamic>> nativeSessionRequest(
    OxHarnessConnectionConfig config,
    String action,
    Map<String, String> fields, {
    required OxHarnessCall call,
  }) async {
    if (config.usesContainer ||
        !config.isConfigured ||
        !oxBrowsableNativeClis.containsKey(config.harness) ||
        (!config.usesDesktop &&
            config.authHeaders().values.every((value) => value.trim().isEmpty))) {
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
        // 本机 Host 按 Agent 的项目启动，空 cwd 取已验证的项目根目录。
        body: {...fields, 'cwd': config.usesDesktop ? '' : fields['cwd'] ?? config.cwd},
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
        throw OxHarnessException('主机拒绝访问，请检查设备凭据。');
      }
      if (response.statusCode == 404 || response.statusCode == 405) {
        throw OxHarnessException('当前主机缺少 CLI 会话浏览功能，请更新 Ox Host。');
      }
      final data = jsonDecode(raw);
      if (response.statusCode == 200 &&
          data is Map<String, dynamic> &&
          data['ok'] == true) {
        return data;
      }
      throw OxHarnessException(
        oxNativeSessionNotice(
          data is Map ? data['code'] : null,
          config.harness,
        ),
      );
    } on FormatException {
      throw OxHarnessException('主机返回的 CLI 会话数据无效。');
    } on TimeoutException {
      throw OxHarnessException('CLI 响应超时，请重试。');
    } on IOException {
      call.throwIfCancelled();
      throw OxHarnessException('暂时无法连接电脑，请检查主机连接。');
    } finally {
      client.close(force: true);
    }
  }
}

String oxNativeSessionNotice(Object? code, String harness) => switch (code) {
  'native_login_required' ||
  'login_required' => '请先在电脑登录 ${oxBrowsableNativeClis[harness] ?? harness}。',
  'native_not_installed' ||
  'not_installed' => '电脑尚未安装 ${oxBrowsableNativeClis[harness] ?? harness}。',
  'native_workspace_denied' || 'native_workspace_invalid' => '主机未允许访问这个工作目录。',
  'native_selection_expired' ||
  'native_selection_changed' ||
  'native_preview_changed' => '电脑会话已更新，请重新选择并预览。',
  'native_settings_changed' => '电脑会话的模型或运行设置已更改，请重新预览。',
  'native_already_bound' => '这条 CLI 会话已经关联其他 Host 会话。',
  'native_store_unavailable' => '主机暂时无法保存会话，请重试。',
  'native_busy' => '电脑正在处理会话，请稍后重试。',
  'sdk_required' || 'native_sdk_required' => '请在运行 Ox Host 的 Python 环境安装或更新 claude-agent-sdk。',
  'native_history_unverified' => '这条会话的导出内容与消息记录无法核对。',
  'native_history_empty' => '这条 CLI 会话还没有可读取的消息。',
  'native_history_limit' || 'native_list_limit' => '会话记录超出主机可读取的范围。',
  'native_timeout' => 'CLI 响应超时，请重试。',
  'native_unsupported' ||
  'unsupported' ||
  'native_unverified_scope' ||
  'unverified_scope' => '当前 CLI 无法按工作目录提供会话。',
  _ => '无法读取电脑上的 CLI 会话，请重试。',
};
