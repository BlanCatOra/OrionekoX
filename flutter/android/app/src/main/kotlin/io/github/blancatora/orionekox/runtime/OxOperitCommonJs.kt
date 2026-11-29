package io.github.blancatora.orionekox.runtime

import org.json.JSONObject

/** 工具与生命周期回调共享同一套包内 CommonJS 解析规则。 */
internal object OxOperitCommonJs {
    val loader = """
              const owns = Function.call.bind(Object.prototype.hasOwnProperty);
              const stringify = JSON.stringify;
              const parse = JSON.parse;
              const readModule = globalThis.__oxReadModule;
              const compile = Function;
              const loaded = new Map();
              class ModuleError extends Error {}
              function requireFrom(directory, request) {
                if (typeof request !== 'string' ||
                    (!request.startsWith('./') && !request.startsWith('../')) ||
                    request.length > 384 || request.includes('\\') || request.includes('\0')) {
                  throw new ModuleError('Invalid relative path');
                }
                const parts = directory ? directory.split('/') : [];
                for (const part of request.split('/')) {
                  if (!part || part === '.') continue;
                  if (part !== '..') parts.push(part);
                  else if (parts.length) parts.pop();
                  else throw new ModuleError('Path outside package');
                }
                const base = parts.join('/');
                const candidates = base ? [base, base + '.js', base + '.json', base + '/index.js'] : ['index.js'];
                for (const path of candidates) {
                  if (loaded.has(path)) return loaded.get(path).exports;
                  let source;
                  try { source = readModule(path); }
                  catch (_) { throw new ModuleError('Unreadable module'); }
                  if (typeof source === 'string') return load(path, source).exports;
                }
                throw new ModuleError('Module not found');
              }
              function load(path, source, tool) {
                const directory = path.slice(0, Math.max(0, path.lastIndexOf('/')));
                const module = {exports: Object.create(null)};
                loaded.set(path, module);
                try {
                  if (path.endsWith('.json')) {
                    module.exports = parse(source);
                  } else {
                    const body = tool ? source + '\n;return typeof ' + tool + " === 'function' ? " + tool + ' : undefined;' : source;
                    module.handler = compile('module', 'exports', 'require', '__filename', '__dirname', body)(
                      module, module.exports, request => requireFrom(directory, request), path, directory
                    );
                  }
                  return module;
                } catch (error) {
                  loaded.delete(path);
                  if (error instanceof ModuleError || tool) throw error;
                  throw new ModuleError('Invalid module');
                }
              }
    """.trimIndent()
    fun registration(
        entry: String,
        source: String,
        methodName: String,
        hostApi: String = "",
        languageTag: String? = null,
    ): String {
        val method = JSONObject.quote(methodName)
        return """
          ${OxOperitCommonJs.loader}
          const hooks = new Map();
          let collecting = false;
          const ignore = () => {};
          const registrations = Object.create(null);
          const localHandlers = new Map();
          const channelName = channel => String(channel ?? '').trim();
          const copy = value => value === undefined ? undefined : parse(stringify(value));
          function off(channel, handler) {
            const key = channelName(channel);
            if (handler !== undefined && localHandlers.get(key) !== handler) return false;
            return localHandlers.delete(key);
          }
          const ipc = Object.freeze({
            on(channel, handler) {
              const key = channelName(channel);
              if (!key || typeof handler !== 'function') throw new Error('Invalid IPC handler');
              localHandlers.set(key, handler);
              return () => off(key, handler);
            },
            off,
            async call(channel, payload, options) {
              const key = channelName(channel);
              const local = options == null || (typeof options === 'object' &&
                (options.targetRuntime == null || options.targetRuntime === 'main') &&
                options.targetContextKey == null);
              const handler = localHandlers.get(key);
              if (!local || !handler) throw new Error('IPC handler unavailable');
              return copy(await handler(copy(payload), {channel: key, currentRuntime: 'main'}));
            }
          });
          registrations.ipc = ipc;
          for (const name of [
            '_m', 'registerToolboxUiModule', 'registerUiRoute', 'registerNavigationEntry',
            'registerDesktopWidget', 'registerAppLifecycleHook', 'registerMessageProcessingPlugin',
            'registerXmlRenderPlugin', 'registerInputMenuTogglePlugin', 'registerChatInputHook',
            'registerChatViewHook', 'registerChatMessageHook', 'registerChatMessageMenuItem',
            'registerChatRuntimeHook', 'registerToolLifecycleHook', 'registerPromptInputHook',
            'registerPromptFinalizeHook', 'registerPromptHistoryHook', 'registerPromptEstimateHistoryHook', 'registerSystemPromptComposeHook',
            'registerToolPromptComposeHook', 'registerPromptEstimateFinalizeHook', 'registerSummaryGenerateHook',
            'registerAiProvider'
          ]) registrations[name] = ignore;
          registrations[$method] = spec => {
            if (!collecting) return;
            const id = typeof spec?.id === 'string' ? spec.id.trim() : '';
            if (!id || typeof spec.function !== 'function') throw new Error('Invalid hook registration');
            if (!hooks.has(id)) hooks.set(id, spec.function);
          };
          globalThis.ToolPkg = Object.freeze(registrations);
          globalThis.Icons = new Proxy(Object.create(null), {
            get: (_, key) => typeof key === 'string' ? key : undefined
          });
          globalThis.console = Object.freeze({log: ignore, info: ignore, warn: ignore, error: ignore, debug: ignore});
          const readEnv = globalThis.__oxReadEnv;
          globalThis.getEnv = key => typeof key === 'string' ? readEnv(key) : '';
          globalThis.getLang = () => ${JSONObject.quote(languageTag ?: "und")};
          const readEvent = globalThis.__oxFinalizeEvent;
          $hostApi
          const main = load(${JSONObject.quote(entry)}, ${JSONObject.quote(source)}).exports;
          if (main && owns(main, 'registerToolPkg') && typeof main.registerToolPkg === 'function') {
            collecting = true;
            try { await main.registerToolPkg(); }
            finally { collecting = false; }
          }
        """.trimIndent()
    }
}
