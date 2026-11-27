// One invocation in a fresh QuickJS context. Sources and JSON inputs are values.
(async function run(request, sleep, readModule, operation) {
  const {source, tool, args, entry} = request;
  const isTool = operation === 'tool';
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
    const hooks = new Map();
    let collecting = false;
    const ignore = () => {};
    const registrations = Object.create(null);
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
    registrations.registerPromptFinalizeHook = spec => {
      if (!collecting) return;
      const id = typeof spec?.id === 'string' ? trim(spec.id) : '';
      if (!id || typeof spec.function !== 'function') throw new Error('Invalid hook registration');
      if (!hooks.has(id)) hooks.set(id, spec.function);
    };
    globalThis.ToolPkg = Object.freeze(registrations);
    globalThis.console = Object.freeze({log: ignore, info: ignore, warn: ignore, error: ignore, debug: ignore});
    try {
      const main = load(entry, source).exports;
      if (main && owns(main, 'registerToolPkg') && typeof main.registerToolPkg === 'function') {
        collecting = true;
        try { await main.registerToolPkg(); }
        finally { collecting = false; }
      }
      if (operation === '--discover-finalize') return 'v' + stringify([...hooks.keys()].sort());
      const handler = hooks.get(args.hookId);
      if (!handler) throw new Error('Hook unavailable');
      return 'v' + (stringify(await handler(args)) ?? 'null');
    } catch (error) {
      return error instanceof ModuleError ? 'm' : 'e';
    }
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
  globalThis.Tools = {System: {sleep(seconds) {
    if (!Number.isFinite(seconds) || seconds < 0 || pending.size >= 256) {
      return Promise.reject(new Error('Invalid delay'));
    }
    const timer = sleep(seconds);
    pending.add(timer);
    timer.then(() => pending.delete(timer), () => pending.delete(timer));
    return timer;
  }}, SoftwareSettings: {writeEnvironmentVariable() {
    const attempt = Promise.reject(new ConfigurationError());
    pending.add(attempt);
    attempt.then(() => pending.delete(attempt), () => pending.delete(attempt));
    return attempt;
  }}};
  try {
    const module = load(entry || '', source, tool);
    const fn = module.exports && owns(module.exports, tool) ? module.exports[tool] : module.handler;
    const handler = typeof fn === 'function' ? fn : owns(globalThis, tool) && globalThis[tool];
    if (typeof handler !== 'function') throw new Error('Missing export');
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
    return 'v' + (stringify(completed ? output : value) ?? 'null');
  } catch (error) {
    if (error instanceof ModuleError) return 'm';
    if (error instanceof ConfigurationError) return 'u';
    throw error;
  }
})
