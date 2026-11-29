/// 由原轮次的执行事件确认的阶段。
enum OxAgentTaskStage {
  thinking('正在思考'),
  tool('正在执行工具'),
  responding('正在生成回复');

  const OxAgentTaskStage(this.label);

  final String label;
}
