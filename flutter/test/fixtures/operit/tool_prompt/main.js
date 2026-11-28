const {catalog, query} = require('./labels.json');

exports.registerToolPkg = () => {
  ToolPkg.registerToolPromptComposeHook({
    id: 'catalog-display',
    async function(event) {
      await Promise.resolve();
      const payload = event.eventPayload;
      if (payload.stage !== 'filter_tool_call_tools') return null;
      if (event.eventName !== payload.stage ||
          payload.functionType !== 'CHAT' ||
          payload.chatHistory.length || payload.preparedHistory.length) {
        throw new Error('Invalid tool prompt event');
      }
      const tools = payload.availableTools.filter((tool) => tool.name !== 'desk_note_add');
      const search = tools.findIndex((tool) => tool.name === 'memory_search');
      if (search >= 0) {
        const [entry] = tools.splice(search, 1);
        tools.unshift({
          ...entry,
          parametersStructured: entry.parametersStructured.map((parameter) =>
            parameter.name === 'query' ? {...parameter, description: query} : parameter),
        });
      }
      return {
        availableTools: tools.map((tool) => tool.name === 'desk_list'
          ? {...tool, description: catalog}
          : tool),
      };
    },
  });
};
