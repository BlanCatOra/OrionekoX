package io.github.blancatora.orionekox.runtime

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
}
