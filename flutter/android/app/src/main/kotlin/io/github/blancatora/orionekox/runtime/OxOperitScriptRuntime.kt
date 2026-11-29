package io.github.blancatora.orionekox.runtime

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.RemoteException
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.Closeable

class OxOperitScriptRuntime(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private var closed = false
    private class ActiveCall(val requestId: String?, val cancel: () -> Unit)
    private val activeCalls = mutableMapOf<Class<out OxOperitScriptService>, ActiveCall>()

    fun release() {
        if (Looper.myLooper() != main.looper) {
            main.post { release() }
            return
        }
        closed = true
        activeCalls.values.toList().forEach { it.cancel() }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        // 通道在后台解码，绑定、计时和本次调用的完成状态统一由主线程持有。
        if (Looper.myLooper() != main.looper) {
            main.post { handle(call, result) }
            return
        }
        if (call.method == "compileTypeScript") {
            compileTypeScript(call, result)
            return
        }
        if (call.method == "cancelHook") {
            val id = call.argument<String>("requestId")
            if (id != null) activeCalls.values.firstOrNull { it.requestId == id }?.cancel?.invoke()
            result.success(null)
            return
        }
        val action = when (call.method) {
            "run" -> OxOperitScriptService.RUN_TOOL
            "discoverFinalize" -> OxOperitScriptService.DISCOVER_FINALIZE
            "runFinalize" -> OxOperitScriptService.RUN_FINALIZE
            "discoverCompose" -> OxOperitScriptService.DISCOVER_COMPOSE
            "runCompose" -> OxOperitScriptService.RUN_COMPOSE
            "discoverToolCompose" -> OxOperitScriptService.DISCOVER_TOOL_COMPOSE
            "runToolCompose" -> OxOperitScriptService.RUN_TOOL_COMPOSE
            "discoverHistory" -> OxOperitScriptService.DISCOVER_HISTORY
            "runHistory" -> OxOperitScriptService.RUN_HISTORY
            "discoverInput" -> OxOperitScriptService.DISCOVER_INPUT
            "runInput" -> OxOperitScriptService.RUN_INPUT
            "discoverSummary" -> OxOperitScriptService.DISCOVER_SUMMARY
            "runSummary" -> OxOperitScriptService.RUN_SUMMARY
            "discoverEstimateHistory" -> OxOperitScriptService.DISCOVER_ESTIMATE_HISTORY
            "runEstimateHistory" -> OxOperitScriptService.RUN_ESTIMATE_HISTORY
            "discoverEstimateFinalize" -> OxOperitScriptService.DISCOVER_ESTIMATE_FINALIZE
            "runEstimateFinalize" -> OxOperitScriptService.RUN_ESTIMATE_FINALIZE
            "discoverToolLifecycle" -> OxOperitScriptService.DISCOVER_TOOL_LIFECYCLE
            "runToolLifecycle" -> OxOperitScriptService.RUN_TOOL_LIFECYCLE
            "runToolLifecycleNotification" -> OxOperitScriptService.RUN_TOOL_LIFECYCLE_NOTIFICATION
            "discoverInputMenu" -> OxOperitInputMenu.DISCOVER
            "createInputMenu" -> OxOperitInputMenu.CREATE
            "toggleInputMenu" -> OxOperitInputMenu.TOGGLE
            else -> { result.notImplemented(); return }
        }
        val isHook = action != OxOperitScriptService.RUN_TOOL
        val source = call.argument<String>("source") ?: ""
        val args = call.argument<String>("arguments") ?: ""
        val tool = call.argument<String>("tool") ?: ""
        val environment = call.argument<String>("environment") ?: "{}"
        val archive = call.argument<ByteArray>("archive")
        val entry = call.argument<String>("entry")
        val planPrompt = call.argument<Boolean>("planPrompt") == true
        val isMenu = OxOperitInputMenu.isMenu(action)
        val languageTag = if (isHook) {
            call.argument<String>("languageTag")?.takeIf { it.length in 1..64 }
        } else null
        val maxArguments = if (isHook && !isMenu) OxOperitHookFiles.MAX_BYTES else OxOperitScriptService.MAX_JSON
        if (source.length !in 1..OxOperitScriptService.MAX_SOURCE ||
            args.length > maxArguments || (!isHook && tool.length !in 1..64) ||
            environment.length > OxOperitScriptService.MAX_SOURCE ||
            (planPrompt && action != OxOperitScriptService.RUN_COMPOSE &&
                action != OxOperitScriptService.RUN_TOOL_COMPOSE &&
                action != OxOperitScriptService.RUN_ESTIMATE_FINALIZE)
        ) {
            result.error("INVALID_SCRIPT", "Operit 脚本或参数超过运行上限", null)
            return
        }
        if ((archive == null) != (entry == null) || (isHook && entry == null) ||
            (entry != null && (entry.length > 384 || !entry.endsWith(".js") ||
                !OxOperitModuleFiles.isModulePath(entry)))
        ) {
            result.error("INVALID_SCRIPT", "Operit 工具包入口无效", null)
            return
        }
        val prepareFiles: (() -> CallFiles)? = archive?.let { bytes ->
            {
                val modules = OxOperitModuleFiles.open(context.cacheDir, bytes)
                try {
                    if (isMenu) modules.verifyInputMenu(requireNotNull(entry), source, action, args, environment)
                    CallFiles(modules, if (isHook) OxOperitHookFiles.open(context.cacheDir, args) else null)
                } catch (error: Throwable) {
                    modules.close()
                    throw error
                }
            }
        }
        connect(action, result, prepareFiles, call.argument<String>("requestId")) { files ->
            Bundle().apply {
                putString("source", source)
                putString("environment", environment)
                putString("entry", entry)
                putBoolean("planPrompt", planPrompt)
                putString("languageTag", languageTag)
                putBinder("modules", files?.modules)
                if (isHook) {
                    files?.hook?.attach(this)
                } else {
                    putString("tool", tool)
                    putString("arguments", args)
                }
            }
        }
    }

    private fun compileTypeScript(call: MethodCall, result: MethodChannel.Result) {
        val arguments = call.arguments as? Map<*, *>
        val source = arguments?.get("source") as? String
        val fileName = arguments?.get("fileName") as? String
        val inspect = arguments?.get("inspectOnly") ?: false
        if (source == null || fileName == null || inspect !is Boolean ||
            !OxOperitTypeScriptCompiler.isValidRequest(fileName, source, inspect)
        ) {
            result.error("INVALID_SCRIPT", "Operit TypeScript 编译参数无效或源码超过 96 KiB", null)
            return
        }
        connect(OxOperitScriptService.COMPILE_TYPESCRIPT, result, prepareFiles = {
            val request = JSONObject().put("fileName", fileName).put("source", source).put("inspectOnly", inspect)
            val hook = OxOperitHookFiles.open(context.cacheDir, request.toString(), OxOperitTypeScriptCompiler.MAX_REQUEST_BYTES)
            CallFiles(null, hook)
        }) { files ->
            Bundle().apply { requireNotNull(files?.hook).attach(this) }
        }
    }

    private fun connect(
        action: Int,
        result: MethodChannel.Result,
        prepareFiles: (() -> CallFiles)?,
        requestId: String? = null,
        createRequest: (CallFiles?) -> Bundle,
    ) {
        val isCompiler = action == OxOperitScriptService.COMPILE_TYPESCRIPT
        val serviceClass = when {
            action == OxOperitScriptService.RUN_TOOL_LIFECYCLE_NOTIFICATION ->
                OxOperitNotificationService::class.java
            OxOperitScriptService.isEstimateAction(action) -> OxOperitEstimateService::class.java
            else -> OxOperitScriptService::class.java
        }
        val failureCode = if (isCompiler) "OPERIT_COMPILE_FAILED" else "OPERIT_RUN_FAILED"
        val timeoutError = if (isCompiler) "Operit TypeScript 编译超时" else "Operit 脚本执行超时"
        val prepareError = if (isCompiler) {
            "无法准备 Operit TypeScript 编译请求"
        } else {
            "无法读取 ToolPkg 或脚本参数超过上限"
        }
        val maxResultBytes = if (isCompiler) OxOperitTypeScriptCompiler.MAX_RESULT_BYTES else OxOperitHookFiles.MAX_BYTES
        if (closed) {
            result.error(failureCode, "Operit 执行环境已关闭", null)
            return
        }
        if (activeCalls.containsKey(serviceClass)) {
            result.error("BUSY", "另一个 Operit 工具正在运行", null)
            return
        }
        object : ServiceConnection {
            private var active = true
            private var bound = false
            private var files: CallFiles? = null
            private val timer = Runnable { finish(error = timeoutError) }

            private fun finish(output: String? = null, error: String? = null, writes: String? = null) {
                if (!active) return
                active = false
                activeCalls.remove(serviceClass)
                main.removeCallbacks(timer)
                if (bound) context.unbindService(this)
                val stored = files
                fun reply() {
                    if (error == null && output != null) {
                        result.success(if (writes == null) output else mapOf("output" to output, "writes" to writes))
                    } else {
                        result.error(failureCode, error ?: "Operit 脚本返回无效", null)
                    }
                }
                if (stored == null) {
                    reply()
                } else {
                    Thread {
                        runCatching { stored.close() }
                        reply()
                    }.start()
                }
            }

            fun start() {
                activeCalls[serviceClass] = ActiveCall(requestId) { finish(error = "Operit 脚本执行已停止") }
                main.postDelayed(timer, 5_000L)
                if (prepareFiles == null) {
                    bind()
                    return
                }
                Thread {
                    val prepared = runCatching(prepareFiles)
                    main.post {
                        val stored = prepared.getOrNull()
                        if (!active) {
                            if (stored != null) Thread { runCatching { stored.close() } }.start()
                        } else if (stored == null) {
                            finish(error = prepareError)
                        } else {
                            files = stored
                            bind()
                        }
                    }
                }.start()
            }

            private fun bind() {
                val intent = Intent(context, serviceClass)
                try {
                    bound = context.bindService(intent, this, Context.BIND_AUTO_CREATE)
                } catch (_: SecurityException) {
                    bound = false
                }
                if (!bound) finish(error = "无法启动 Operit 执行环境")
            }

            override fun onServiceConnected(name: ComponentName, service: IBinder) {
                if (!active) return
                val reply = Messenger(Handler(Looper.getMainLooper()) { response ->
                    if (!active) return@Handler true
                    val error = response.data.getString("error")
                    val hook = files?.hook
                    if (error != null || hook == null || !response.data.getBoolean("hookReady")) {
                        finish(output = response.data.getString("output"), error = error, writes = response.data.getString("writes"))
                    } else {
                        Thread {
                            val output = runCatching { hook.result(maxResultBytes) }.getOrNull()
                            main.post { finish(output = output) }
                        }.start()
                    }
                    true
                })
                try {
                    Messenger(service).send(Message.obtain(null, action).apply {
                        replyTo = reply
                        data = createRequest(files)
                    })
                } catch (_: RemoteException) {
                    finish(error = "Operit 执行环境已退出")
                }
            }

            override fun onServiceDisconnected(name: ComponentName) {
                finish(error = "Operit 执行环境已退出")
            }

            override fun onBindingDied(name: ComponentName) {
                finish(error = "Operit 执行环境已退出")
            }

            override fun onNullBinding(name: ComponentName) {
                finish(error = "Operit 执行环境未就绪")
            }
        }.start()
    }

    private class CallFiles(val modules: OxOperitModuleFiles?, val hook: OxOperitHookFiles?) : Closeable {
        override fun close() {
            try { modules?.close() } finally { hook?.close() }
        }
    }

    companion object {
        const val CHANNEL = "orionekox/operit_script"
    }
}
