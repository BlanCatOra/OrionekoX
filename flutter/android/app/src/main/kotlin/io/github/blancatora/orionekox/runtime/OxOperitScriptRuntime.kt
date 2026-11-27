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

class OxOperitScriptRuntime(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private var running = false

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "run") {
            result.notImplemented()
            return
        }
        val source = call.argument<String>("source") ?: ""
        val args = call.argument<String>("arguments") ?: ""
        val tool = call.argument<String>("tool") ?: ""
        val environment = call.argument<String>("environment") ?: "{}"
        val archive = call.argument<ByteArray>("archive")
        val entry = call.argument<String>("entry")
        if (source.length !in 1..OxOperitScriptService.MAX_SOURCE ||
            args.length > OxOperitScriptService.MAX_JSON || tool.length !in 1..64 ||
            environment.length > OxOperitScriptService.MAX_SOURCE
        ) {
            result.error("INVALID_SCRIPT", "Operit 脚本或参数超过运行上限", null)
            return
        }
        if ((archive == null) != (entry == null) ||
            (entry != null && (entry.length > 384 || !entry.endsWith(".js") ||
                !OxOperitModuleFiles.isModulePath(entry)))
        ) {
            result.error("INVALID_SCRIPT", "Operit 工具包入口无效", null)
            return
        }
        if (running) {
            result.error("BUSY", "另一个 Operit 工具正在运行", null)
            return
        }
        running = true
        object : ServiceConnection {
            private var active = true
            private var bound = false
            private var modules: OxOperitModuleFiles? = null
            private val timer = Runnable { finish(error = "Operit 工具执行超时") }

            private fun finish(output: String? = null, error: String? = null, writes: String? = null) {
                if (!active) return
                active = false
                running = false
                main.removeCallbacks(timer)
                if (bound) context.unbindService(this)
                runCatching { modules?.close() }
                if (error == null && output != null) {
                    result.success(if (writes == null) output else mapOf("output" to output, "writes" to writes))
                } else {
                    result.error("OPERIT_RUN_FAILED", error ?: "Operit 工具返回无效", null)
                }
            }

            fun start() {
                main.postDelayed(timer, 5_000L)
                if (archive == null) {
                    bind()
                    return
                }
                Thread {
                    val prepared = runCatching { OxOperitModuleFiles.open(context.cacheDir, archive) }
                    main.post {
                        val files = prepared.getOrNull()
                        if (!active) {
                            runCatching { files?.close() }
                        } else if (files == null) {
                            finish(error = "无法读取 ToolPkg 模块")
                        } else {
                            modules = files
                            bind()
                        }
                    }
                }.start()
            }

            private fun bind() {
                val intent = Intent(context, OxOperitScriptService::class.java)
                try {
                    bound = context.bindService(intent, this, Context.BIND_AUTO_CREATE)
                } catch (_: SecurityException) {
                    bound = false
                }
                if (!bound) finish(error = "无法启动 Operit 执行环境")
            }

            override fun onServiceConnected(name: ComponentName, service: IBinder) {
                if (!active) return
                val reply = Messenger(Handler(Looper.getMainLooper()) {
                    finish(output = it.data.getString("output"), error = it.data.getString("error"), writes = it.data.getString("writes"))
                    true
                })
                try {
                    Messenger(service).send(Message.obtain(null, OxOperitScriptService.RUN_TOOL).apply {
                        replyTo = reply
                        data = Bundle().apply {
                            putString("source", source)
                            putString("tool", tool)
                            putString("arguments", args)
                            putString("environment", environment)
                            putString("entry", entry)
                            putBinder("modules", modules)
                        }
                    })
                } catch (_: RemoteException) {
                    finish(error = "Operit 执行环境已退出")
                }
            }

            override fun onServiceDisconnected(name: ComponentName) {
                finish(error = "Operit 执行环境已退出")
            }

            override fun onNullBinding(name: ComponentName) {
                finish(error = "Operit 执行环境未就绪")
            }
        }.start()
    }

    companion object {
        const val CHANNEL = "orionekox/operit_script"
    }
}
