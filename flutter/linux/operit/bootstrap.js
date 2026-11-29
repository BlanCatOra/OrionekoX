// One invocation in a fresh QuickJS context. Sources and JSON inputs are values.
(async function run(request, sleep, readModule, operation) {
  const {source, tool, args, entry} = request;
  const writableTool = operation === '--tool-with-settings';
  const isTool = operation === 'tool' || writableTool;
  if (typeof source !== 'string' || (isTool
    ? !/^[A-Za-z_][A-Za-z0-9_]{0,63}$/.test(tool)
    : typeof entry !== 'string' || !entry)) {
    throw new Error('Invalid script request');
  }
  const owns = Function.call.bind(Object.prototype.hasOwnProperty);
  const values = request.environment || Object.create(null);
  const trim = Function.call.bind(String.prototype.trim);
  globalThis.getEnv = key => {
    if (typeof key !== 'string') return '';
    const name = trim(key);
    return owns(values, name) && typeof values[name] === 'string' ? values[name] : '';
  };
  const stringify = JSON.stringify;
  const parse = JSON.parse;
  const compile = Function;
  const cache = new Map();
  class ModuleError extends Error {}
  class ConfigurationError extends Error {
    constructor() { super('Linux 工具包配置仅支持读取'); }
  }

  function localIpc() {
    const handlers = new Map();
    const name = channel => trim(String(channel ?? ''));
    const copy = value => value === undefined ? undefined : parse(stringify(value));
    function off(channel, handler) {
      const key = name(channel);
      if (handler !== undefined && handlers.get(key) !== handler) return false;
      return handlers.delete(key);
    }
    return Object.freeze({
      on(channel, handler) {
        const key = name(channel);
        if (!key || typeof handler !== 'function') throw new Error('Invalid IPC handler');
        handlers.set(key, handler);
        return () => off(key, handler);
      },
      off,
      async call(channel, payload, options) {
        const key = name(channel);
        const local = options == null || (typeof options === 'object' &&
          (options.targetRuntime == null || options.targetRuntime === 'main') &&
          options.targetContextKey == null);
        const handler = handlers.get(key);
        if (!local || !handler) throw new Error('IPC handler unavailable');
        return copy(await handler(copy(payload), {channel: key, currentRuntime: 'main'}));
      }
    });
  }

  function requireFrom(directory, request) {
    if (typeof request !== 'string' || request.length > 384 ||
        (!request.startsWith('./') && !request.startsWith('../')) ||
        request.includes('\\') || request.includes('\0')) throw new ModuleError();
    const parts = directory ? directory.split('/') : [];
    for (const part of request.split('/')) {
      if (!part || part === '.') continue;
      if (part !== '..') parts.push(part);
      else if (parts.length) parts.pop();
      else throw new ModuleError();
    }
    const base = parts.join('/');
    const paths = base ? [base, base + '.js', base + '.json', base + '/index.js'] : ['index.js'];
    for (const path of paths) {
      if (cache.has(path)) return cache.get(path).exports;
      let source;
      try { source = readModule(path); }
      catch (_) { throw new ModuleError(); }
      if (typeof source === 'string') return load(path, source).exports;
    }
    throw new ModuleError();
  }
  function load(path, source, name) {
    const directory = path.slice(0, Math.max(0, path.lastIndexOf('/')));
    const module = {exports: Object.create(null)};
    cache.set(path, module);
    try {
      if (path.endsWith('.json')) {
        module.exports = parse(source);
      } else {
        const code = name ? source + '\n;return typeof ' + name + " === 'function' ? " + name + ' : undefined;' : source;
        if (!entry) {
          globalThis.module = module;
          globalThis.exports = module.exports;
        }
        module.handler = compile('module', 'exports', 'require', '__filename', '__dirname', code)(
          module, module.exports, entry ? key => requireFrom(directory, key) : undefined, path, directory
        );
      }
      return module;
    } catch (error) {
      cache.delete(path);
      if (name || error instanceof ModuleError) throw error;
      throw new ModuleError();
    }
  }

  if (!isTool) {
    const isMenu = operation.endsWith('-input-menu');
    const registration = isMenu ? 'registerInputMenuTogglePlugin'
      : operation.endsWith('-tool-lifecycle') ? 'registerToolLifecycleHook'
      : operation.endsWith('-tool-compose') ? 'registerToolPromptComposeHook'
      : operation.endsWith('-compose') ? 'registerSystemPromptComposeHook'
      : operation.endsWith('-estimate-history') ? 'registerPromptEstimateHistoryHook'
      : operation.endsWith('-estimate-finalize') ? 'registerPromptEstimateFinalizeHook'
      : operation.endsWith('-history') ? 'registerPromptHistoryHook'
      : operation.endsWith('-input') ? 'registerPromptInputHook'
      : operation.endsWith('-summary') ? 'registerSummaryGenerateHook'
      : 'registerPromptFinalizeHook';
    const hooks = new Map();
    let collecting = false;
    const ignore = () => {};
    const registrations = Object.create(null);
    const ipc = localIpc();
    registrations.ipc = ipc;
    for (const name of [
      '_m', 'registerToolboxUiModule', 'registerUiRoute', 'registerNavigationEntry',
      'registerDesktopWidget', 'registerAppLifecycleHook', 'registerMessageProcessingPlugin',
      'registerXmlRenderPlugin', 'registerInputMenuTogglePlugin', 'registerChatInputHook',
      'registerChatViewHook', 'registerChatMessageHook', 'registerChatMessageMenuItem',
      'registerChatRuntimeHook', 'registerToolLifecycleHook', 'registerPromptInputHook',
      'registerPromptFinalizeHook', 'registerPromptHistoryHook', 'registerPromptEstimateHistoryHook',
      'registerSystemPromptComposeHook', 'registerToolPromptComposeHook',
      'registerPromptEstimateFinalizeHook', 'registerSummaryGenerateHook', 'registerAiProvider'
    ]) registrations[name] = ignore;
    registrations[registration] = spec => {
      if (!collecting) return;
      const id = typeof spec?.id === 'string' ? trim(spec.id) : '';
      if (!id || typeof spec.function !== 'function') throw new Error('Invalid hook registration');
      if (!hooks.has(id)) hooks.set(id, spec.function);
    };
    globalThis.ToolPkg = Object.freeze(registrations);
    globalThis.Icons = new Proxy(Object.create(null), {
      get: (_, key) => typeof key === 'string' ? key : undefined
    });
    globalThis.console = Object.freeze({log: ignore, info: ignore, warn: ignore, error: ignore, debug: ignore});
    const languageTag = typeof request.languageTag === 'string' ? request.languageTag : 'und';
    globalThis.getLang = () => languageTag;
    const menu = isMenu ? inputMenuHost() : null;
    try {
      const main = load(entry, source).exports;
      if (main && owns(main, 'registerToolPkg') && typeof main.registerToolPkg === 'function') {
        collecting = true;
        try { await main.registerToolPkg(); }
        finally { collecting = false; }
      }
      const discover = operation.startsWith('--discover-');
      if (discover || isMenu) {
        const ids = [...hooks.keys()];
        if (isMenu && (ids.length > 128 || ids.some(id => id.length > 256))) {
          throw new Error('Invalid menu registrations');
        }
        if (discover) return 'v' + stringify(ids.sort());
      }
      const handler = hooks.get(args.hookId);
      if (!handler) throw new Error('Hook unavailable');
      if (request.planPrompt === true) {
        const id = operation === '--run-compose' ? 'plan_mode_prompt'
          : operation === '--run-tool-compose' ? 'plan_mode_tool_prompt'
          : operation === '--run-estimate-finalize' ? 'plan_mode_prompt_estimate_finalize'
          : null;
        const chatId = args.eventPayload?.chatId;
        if (!id || args.toolPkgId !== 'com.operit.plan_mode_bundle' ||
            args.hookId !== id || typeof chatId !== 'string' || !chatId) {
          throw new Error('Invalid planning request');
        }
        await ipc.call('plan_mode.enable', [chatId]);
        if (await ipc.call('plan_mode.is_enabled', [chatId]) !== true) {
          throw new Error('Planning state unavailable');
        }
      }
      if (menu) {
        return 'v' + await (operation === '--create-input-menu'
          ? menu.create(handler, args)
          : menu.toggle(handler, args));
      }
      return 'v' + (stringify(await handler(args)) ?? 'null');
    } catch (error) {
      if (error instanceof ModuleError) return 'm';
      if (error instanceof ConfigurationError) return 'u';
      return 'e';
    }
  }

  function settingsHost(readOnlyMessage) {
    const writes = Object.create(null);
    const readEnv = globalThis.getEnv;
    let accepting = false, failure, attempts = 0;
    globalThis.getEnv = key => typeof key === 'string' && owns(writes, key)
      ? writes[key] : readEnv(key);
    return {
      async writeEnvironmentVariable(key, value) {
        if (!accepting) throw new Error(readOnlyMessage);
        const requested = value ?? '';
        if (++attempts > 128 || typeof key !== 'string' ||
            typeof requested !== 'string' || requested.length > 8192) {
          failure = new Error('Invalid settings write');
          throw failure;
        }
        if (!owns(values, key)) {
          failure = new ConfigurationError();
          throw failure;
        }
        const stored = trim(requested);
        writes[key] = stored;
        return {key, requestedValue: requested, value: stored || null,
                exists: !!stored, cleared: !stored};
      },
      open() { accepting = true; },
      close() { accepting = false; },
      result() {
        if (failure) throw failure;
        return stringify(writes);
      }
    };
  }

  function inputMenuHost() {
    const settings = settingsHost('Menu settings are read-only');
    const isArray = Array.isArray;
    globalThis.Tools = Object.freeze({SoftwareSettings: Object.freeze({
      writeEnvironmentVariable: settings.writeEnvironmentVariable
    })});

    function items(json) {
      if (json === 'null') return [];
      if (json.length > 96 * 1024) throw new Error('Menu response too large');
      const value = parse(json);
      const rows = isArray(value) ? value : value?.toggles;
      if (!isArray(rows) || rows.length > 128) throw new Error('Invalid menu response');
      return rows;
    }

    return {
      async create(handler, event) {
        const json = stringify(await handler(event)) ?? 'null';
        items(json);
        return json;
      },
      async toggle(handler, event) {
        const {toggleId, ...payload} = event.eventPayload;
        const json = stringify(await handler({
          ...event, eventPayload: {...payload, action: 'create'}
        })) ?? 'null';
        const rows = items(json);
        let offered = false;
        for (let i = 0; i < rows.length; ++i) {
          const row = rows[i];
          if (typeof row?.id === 'string' && trim(row.id) === toggleId &&
              typeof row.title === 'string' && trim(row.title)) {
            offered = true;
            break;
          }
        }
        if (!offered) throw new Error('Menu item is unavailable');
        settings.open();
        try { await handler(event); }
        finally { settings.close(); }
        return '{"writes":' + settings.result() + '}';
      }
    };
  }

  const pending = new Set();
  let completed = false, output, signal;
  const finished = new Promise(resolve => { signal = resolve; });
  globalThis.complete = value => {
    if (!completed) {
      completed = true;
      output = value;
      signal();
    }
  };
  globalThis.fail = value => { throw new Error(String(value)); };
  const settings = writableTool ? settingsHost('Tool settings are read-only') : null;
  function track(task) {
    pending.add(task);
    task.then(() => pending.delete(task), () => pending.delete(task));
    return task;
  }
  globalThis.Tools = {System: {sleep(seconds) {
    if (!Number.isFinite(seconds) || seconds < 0 || pending.size >= 256) {
      return Promise.reject(new Error('Invalid delay'));
    }
    return track(sleep(seconds));
  }}, SoftwareSettings: {writeEnvironmentVariable(key, value) {
    return track(settings ? settings.writeEnvironmentVariable(key, value)
      : Promise.reject(new ConfigurationError()));
  }}};
  try {
    const module = load(entry || '', source, tool);
    const fn = module.exports && owns(module.exports, tool) ? module.exports[tool] : module.handler;
    const handler = typeof fn === 'function' ? fn : owns(globalThis, tool) && globalThis[tool];
    if (typeof handler !== 'function') throw new Error('Missing export');
    settings?.open();
    let value = handler(args);
    if (value && typeof value.then === 'function') {
      try { value = await Promise.race([value, finished]); }
      catch (error) {
        if (error instanceof ModuleError) return 'm';
        if (error instanceof ConfigurationError) return 'u';
        return 'e';
      }
    } else if (value === undefined) {
      while (!completed && pending.size) await Promise.race([finished, ...pending]);
    }
    settings?.close();
    const json = stringify(completed ? output : value) ?? 'null';
    const changes = settings?.result() ?? '{}';
    return changes === '{}' ? 'v' + json : 'w' + changes + '\n' + json;
  } catch (error) {
    if (error instanceof ModuleError) return 'm';
    if (error instanceof ConfigurationError) return 'u';
    throw error;
  }
})
