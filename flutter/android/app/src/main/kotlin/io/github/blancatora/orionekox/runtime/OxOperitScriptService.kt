package io.github.blancatora.orionekox.runtime

import android.app.Service
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.RemoteException
import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.QuickJsInterruptedException
import com.dokar.quickjs.binding.asyncFunction
import com.dokar.quickjs.binding.function
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withTimeout
import org.json.JSONObject

/** 在 Android 隔离进程中执行选中的 Operit 工具。 */
class OxOperitScriptService : Service() {
    private val jobs = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val inbox = Messenger(Handler(Looper.getMainLooper()) { request ->
        if (request.what != RUN_TOOL) return@Handler false
        val recipient = request.replyTo ?: return@Handler false
        val args = request.data
        jobs.launch {
            val response = try {
                val source = args.getString("source") ?: ""
                val arguments = args.getString("arguments") ?: ""
                val tool = args.getString("tool") ?: ""
                require(source.length in 1..MAX_SOURCE && arguments.length <= MAX_JSON)
                require(TOOL_NAME.matches(tool))
                val entry = args.getString("entry")
                val modules = args.getBinder("modules")
                require((entry == null) == (modules == null))
                val environment = args.getString("environment") ?: "{}"
                require(environment.length <= MAX_SOURCE)
                evaluate(source, tool, arguments, entry, modules, JSONObject(environment))
            } catch (_: TimeoutCancellationException) {
                failure("Operit 工具执行超时")
            } catch (_: QuickJsInterruptedException) {
                failure("Operit 工具执行超时")
            } catch (error: CancellationException) {
                throw error
            } catch (_: LinkageError) {
                failure("Operit JavaScript 引擎无法启动")
            } catch (_: Exception) {
                failure("Operit 工具执行失败，请检查脚本和参数")
            }
            try {
                recipient.send(Message.obtain(null, RUN_TOOL).apply { data = response })
            } catch (_: RemoteException) {
                // 调用方已离开。
            }
        }
        true
    })

    override fun onBind(intent: Intent): IBinder = inbox.binder

    override fun onDestroy() {
        jobs.cancel()
        super.onDestroy()
    }

    private suspend fun evaluate(
        source: String,
        tool: String,
        arguments: String,
        entry: String?,
        modules: IBinder?,
        environment: JSONObject,
    ): Bundle =
        withTimeout(EXECUTION_TIMEOUT) {
            QuickJs.create(Dispatchers.Default).use { engine ->
                engine.memoryLimit = 16L * 1024L * 1024L
                engine.maxStackSize = 256L * 1024L
                engine.evaluationTimeoutMillis = EXECUTION_TIMEOUT
                engine.asyncFunction("__oxSleep") { args ->
                    val seconds = (args.firstOrNull() as? Number)?.toDouble()
                    require(seconds != null && seconds.isFinite() && seconds >= 0)
                    delay((seconds * 1000).toLong().coerceAtMost(EXECUTION_TIMEOUT + 1))
                    null
                }
                val writes = JSONObject()
                engine.function("__oxReadEnv") { args ->
                    val key = (args.firstOrNull() as? String)?.trim()
                    if (key == null) "" else environment.optString(key, "")
                }
                engine.function("__oxWriteEnv") { args ->
                    val key = (args.getOrNull(0) as? String)?.trim()
                    val value = (args.getOrNull(1) as? String)?.trim()
                    if (key == null || value == null || !environment.has(key) ||
                        value.toByteArray(Charsets.UTF_8).size > 8192) {
                        false
                    } else {
                        writes.put(key, value)
                        environment.put(key, value)
                        true
                    }
                }
                val published = CompletableDeferred<String>()
                engine.function("__oxPublish") { args ->
                    val value = args.firstOrNull() as? String
                    if (value != null) published.complete(value)
                    null
                }
                if (modules != null) {
                    engine.function("__oxReadModule") { args ->
                        val path = args.firstOrNull() as? String
                        path?.let { OxOperitModuleFiles.readFrom(modules, it) }
                    }
                }
                val inputs = "${JSONObject.quote(tool)}, ${JSONObject.quote(arguments)}"
                val script = if (entry == null) {
                    "$BOOTSTRAP\n$source\n;await __oxInvoke($inputs);"
                } else {
                    "$BOOTSTRAP\nawait __oxInvoke($inputs, ${JSONObject.quote(entry)}, ${JSONObject.quote(source)});"
                }
                val result = coroutineScope {
                    val evaluation = async { engine.evaluate<String>(script) }
                    val value = select<String> {
                        published.onAwait { it }
                        evaluation.onAwait { it }
                    }
                    evaluation.cancelAndJoin()
                    value
                }
                if (result == "e") return@withTimeout failure("Operit 工具返回了 Promise 拒绝")
                if (result == "m") return@withTimeout failure("无法加载 ToolPkg 模块，请检查引用路径与包内文件")
                require(result.startsWith('v') && result.length <= MAX_JSON + 1)
                Bundle().apply {
                    putString("output", result.substring(1))
                    if (writes.length() > 0) {
                        val changes = writes.toString()
                        require(changes.length <= MAX_SOURCE)
                        putString("writes", changes)
                    }
                }
            }
        }

    private fun failure(message: String) = Bundle().apply { putString("error", message) }

    companion object {
        const val RUN_TOOL = 1
        const val MAX_SOURCE = 96 * 1024
        const val MAX_JSON = 24 * 1024
        private const val EXECUTION_TIMEOUT = 1_500L
        private val TOOL_NAME = Regex("[A-Za-z_][A-Za-z0-9_]{0,63}$")

        private val BOOTSTRAP = """
            globalThis.__oxInvoke = (function () {
              const owns = Function.call.bind(Object.prototype.hasOwnProperty);
              const stringify = JSON.stringify;
              const parse = JSON.parse;
              const sleep = globalThis.__oxSleep;
              const publish = globalThis.__oxPublish;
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
              const pending = new Set();
              let completed = false;
              let output;
              let signal;
              const finished = new Promise(resolve => { signal = resolve; });
              globalThis.exports = Object.create(null);
              globalThis.module = {exports: globalThis.exports};
              globalThis.complete = function (value) {
                if (!completed) {
                  completed = true;
                  output = value;
                  signal();
                }
              };
              globalThis.fail = function (value) { throw new Error(String(value)); };
              const readEnv = globalThis.__oxReadEnv;
              const writeEnv = globalThis.__oxWriteEnv;
              globalThis.getEnv = key => typeof key === 'string' ? readEnv(key) : '';
              globalThis.Tools = {System: {sleep: function (seconds) {
                if (!Number.isFinite(seconds) || seconds < 0 || pending.size >= 256) {
                  return Promise.reject(new Error('Invalid delay'));
                }
                const task = sleep(seconds);
                pending.add(task);
                task.then(() => pending.delete(task), () => pending.delete(task));
                return task;
              }}, SoftwareSettings: {writeEnvironmentVariable: function (key, value) {
                const task = Promise.resolve().then(() => {
                  const requested = value == null ? '' : String(value);
                  if (typeof key !== 'string' || !writeEnv(key, requested)) {
                    throw new Error('此工具未获该配置项的写入权限，或值过长');
                  }
                  const stored = requested.trim();
                  return {key: key.trim(), requestedValue: requested, value: stored || null,
                    exists: !!stored, cleared: !stored};
                });
                pending.add(task);
                task.then(() => pending.delete(task), () => pending.delete(task));
                return task;
              }}};
              return async function (name, args, entry, source) {
                function failed(code) {
                  publish(code);
                  return code;
                }
                let result;
                try {
                  const module = entry ? load(entry, source, name) : globalThis.module;
                  const provider = module.exports;
                  let handler = provider && owns(provider, name)
                    ? provider[name]
                    : (entry ? module.handler : globalThis.exports[name]);
                  if (typeof handler !== 'function' && owns(globalThis, name)) {
                    handler = globalThis[name];
                  }
                  if (typeof handler !== 'function') throw new Error('Missing export');
                  result = handler(parse(args));
                  if (result && typeof result.then === 'function') {
                    try { result = await Promise.race([result, finished]); }
                    catch (error) { return failed(error instanceof ModuleError ? 'm' : 'e'); }
                  } else if (result === undefined) {
                    while (!completed && pending.size) await Promise.race([finished, ...pending]);
                  }
                } catch (error) {
                  if (error instanceof ModuleError) return failed('m');
                  throw error;
                }
                const payload = 'v' + (stringify(completed ? output : result) ?? 'null');
                publish(payload);
                return payload;
              };
            })();
        """.trimIndent()
    }
}
