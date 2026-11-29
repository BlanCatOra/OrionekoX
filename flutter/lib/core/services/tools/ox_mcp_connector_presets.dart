enum OxMcpConnectorPreset {
  github(
    'GitHub',
    '查阅仓库、Issue 和 Pull Request',
    'https://api.githubcopilot.com/mcp/readonly',
    'https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md',
  ),
  gmail(
    'Gmail',
    '搜索和查阅邮件',
    'https://gmailmcp.googleapis.com/mcp/v1self',
    'https://developers.google.com/workspace/guides/configure-mcp-servers',
  ),
  slack(
    'Slack',
    '查找工作区频道和消息',
    'https://mcp.slack.com/mcp',
    'https://docs.slack.dev/ai/slack-mcp-server/',
  );

  const OxMcpConnectorPreset(
    this.label,
    this.description,
    this.endpoint,
    this.guide,
  );

  final String label;
  final String description;
  final String endpoint;
  final String guide;

  static OxMcpConnectorPreset? fromId(String id) =>
      values.where((preset) => preset.name == id).firstOrNull;
}
