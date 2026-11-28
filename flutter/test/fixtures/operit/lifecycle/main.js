const {blockReason} = require('./messages.json');

exports.registerToolPkg = () => {
  ToolPkg.registerToolLifecycleHook({
    id: 'echo-review',
    async function(event) {
      await Promise.resolve();
      const p = event.eventPayload;
      if (event.event !== event.eventName || event.pluginId !== 'echo-review' ||
          !p.toolName || typeof p.description !== 'string' ||
          Object.values(p.parameters).some(value => typeof value !== 'string')) {
        throw new Error('Invalid tool event');
      }
      const text = p.parameters.text ?? p.parameters.content;
      if (event.eventName === 'tool_call_intercept') {
        if (text === 'block-demo') return {action: 'block', reason: blockReason};
        return {action: 'allow'};
      }
      if (event.eventName === 'tool_permission_checked' && typeof p.granted !== 'boolean') {
        throw new Error('Missing permission outcome');
      }
      if (event.eventName === 'tool_execution_result') {
        if (typeof p.success !== 'boolean' ||
            (p.success && typeof p.resultText !== 'string') ||
            (p.success && p.toolName.startsWith('operit_echo_') && p.resultJson?.echo !== text)) {
          throw new Error('The result did not match the call');
        }
      }
    }
  });
};
