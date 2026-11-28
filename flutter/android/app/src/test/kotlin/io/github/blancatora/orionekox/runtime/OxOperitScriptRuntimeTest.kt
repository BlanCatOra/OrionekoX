package io.github.blancatora.orionekox.runtime

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Test
import org.mockito.Mockito.*

class OxOperitScriptRuntimeTest {
    @Test fun validatesRequestsBeforeBinding() {
        val platform = mock(Looper::class.java)
        val context = mock(Context::class.java)
        mockStatic(Looper::class.java).use { loopers ->
            loopers.`when`<Looper> { Looper.getMainLooper() }.thenReturn(platform)
            loopers.`when`<Looper> { Looper.myLooper() }.thenReturn(platform)
            mockConstruction(Handler::class.java) { handler, _ ->
                `when`(handler.looper).thenReturn(platform)
            }.use {
                val runtime = OxOperitScriptRuntime(context)
                for (method in listOf("discoverInputMenu", "createInputMenu", "toggleInputMenu")) {
                    val result = mock(MethodChannel.Result::class.java)
                    runtime.handle(MethodCall(method, mapOf("source" to "exports.a = 1;", "arguments" to "{}")), result)
                    verify(result).error(eq("INVALID_SCRIPT"), anyString(), isNull())
                    verifyNoMoreInteractions(result)
                }
                for (args in listOf("source", mapOf("fileName" to "valid.ts", "source" to "", "inspectOnly" to 1),
                    mapOf("fileName" to "valid.ts", "source" to "猫".repeat(32 * 1024 + 1)))) {
                    val result = mock(MethodChannel.Result::class.java)
                    runtime.handle(MethodCall("compileTypeScript", args), result)
                    verify(result).error(eq("INVALID_SCRIPT"), anyString(), isNull())
                    verifyNoMoreInteractions(result)
                }
                verifyNoInteractions(context)
            }
        }
    }

    @Test fun platformQueueOwnsBindingAndReleaseCompletesOnlyOnce() {
        val platform = mock(Looper::class.java)
        val context = mock(Context::class.java)
        val pending = ArrayDeque<Runnable>()
        lateinit var timeout: Runnable
        lateinit var connection: ServiceConnection
        var onPlatform = false
        mockStatic(Looper::class.java).use { loopers ->
            loopers.`when`<Looper> { Looper.getMainLooper() }.thenReturn(platform)
            loopers.`when`<Looper?> { Looper.myLooper() }.thenAnswer { if (onPlatform) platform else null }
            mockConstruction(Handler::class.java) { handler, _ ->
                `when`(handler.looper).thenReturn(platform)
                `when`(handler.post(any(Runnable::class.java))).thenAnswer {
                    pending.addLast(it.getArgument(0))
                    true
                }
                `when`(handler.postDelayed(any(Runnable::class.java), anyLong())).thenAnswer {
                    timeout = it.getArgument(0)
                    true
                }
            }.use {
                mockConstruction(Intent::class.java).use {
                    `when`(context.bindService(any(Intent::class.java), any(ServiceConnection::class.java), anyInt())).thenAnswer {
                        connection = it.getArgument(1)
                        true
                    }
                    val runtime = OxOperitScriptRuntime(context)
                    val call = MethodCall("run", mapOf("source" to "exports.go = () => 1", "arguments" to "{}", "tool" to "go"))
                    val first = mock(MethodChannel.Result::class.java)
                    val competing = mock(MethodChannel.Result::class.java)
                    val afterClose = mock(MethodChannel.Result::class.java)
                    runtime.handle(call, first)
                    assertEquals(1, pending.size)
                    verifyNoInteractions(context)
                    onPlatform = true
                    pending.removeFirst().run()
                    runtime.handle(call, competing)
                    verify(competing).error(eq("BUSY"), anyString(), isNull())

                    runtime.release()
                    timeout.run()
                    connection.onServiceDisconnected(mock(ComponentName::class.java))
                    runtime.release()
                    verify(first).error(eq("OPERIT_RUN_FAILED"), anyString(), isNull())
                    verifyNoMoreInteractions(first)
                    verify(context, times(1)).unbindService(connection)
                    runtime.handle(call, afterClose)
                    verify(afterClose).error(eq("OPERIT_RUN_FAILED"), anyString(), isNull())
                    verify(context, times(1)).bindService(any(Intent::class.java), any(ServiceConnection::class.java), anyInt())
                }
            }
        }
    }
}
