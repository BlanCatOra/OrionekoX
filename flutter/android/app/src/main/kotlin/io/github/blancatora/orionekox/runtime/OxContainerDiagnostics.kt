package io.github.blancatora.orionekox.runtime

/** 合并同一轮诊断，只在仍有调用方等待时继续统计磁盘。 */
internal class OxContainerDiagnostics(
    private val scan: () -> String,
    private val post: (() -> Unit) -> Unit,
) {
    private data class Waiter(val owner: Long?, val reply: (String) -> Unit)
    private class Job(val waiters: MutableList<Waiter>) {
        lateinit var thread: Thread
    }

    private var current: Job? = null
    private var closed = false

    @Synchronized
    fun request(owner: Long?, reply: (String) -> Unit) {
        if (closed) {
            post { reply("") }
            return
        }
        val waiter = Waiter(owner, reply)
        current?.let {
            it.waiters.add(waiter)
            return
        }
        val job = Job(mutableListOf(waiter))
        current = job
        job.thread = Thread({
            val value = try {
                scan()
            } catch (_: InterruptedException) {
                ""
            } catch (error: Exception) {
                "诊断失败：${error.message ?: error.javaClass.simpleName}"
            }
            post { complete(job, value) }
        }, "ox-container-diagnostics")
        job.thread.isDaemon = true
        job.thread.start()
    }

    private fun complete(job: Job, value: String) {
        val ready = synchronized(this) {
            if (current !== job) return
            current = null
            job.waiters.toList()
        }
        ready.forEach { it.reply(value) }
    }

    fun cancel(owner: Long) = remove(owner, closing = false)

    fun close() = remove(null, closing = true)

    private fun remove(owner: Long?, closing: Boolean) {
        val removed = synchronized(this) {
            if (closing) closed = true
            val job = current ?: return
            val cancelled = job.waiters.filter { closing || it.owner == owner }
            job.waiters.removeAll(cancelled.toSet())
            if (job.waiters.isEmpty()) {
                current = null
                job.thread.interrupt()
            }
            cancelled
        }
        if (removed.isNotEmpty()) post { removed.forEach { it.reply("") } }
    }
}
