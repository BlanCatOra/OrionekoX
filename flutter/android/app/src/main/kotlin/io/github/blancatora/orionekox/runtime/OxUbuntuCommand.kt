package io.github.blancatora.orionekox.runtime

import java.io.File
import java.io.IOException

/** Reuse the PTY launch plan in an Android shell child. */
internal object OxUbuntuCommand {
    private const val launcher = ".ox-ubuntu.sh"
    private val runtimeKeys = listOf(
        "HOME", "PATH", "LD_LIBRARY_PATH", "TMPDIR", "PROOT_LOADER",
        "PROOT_LOADER_32", "PROOT_TMP_DIR", "PROOT_NO_SECCOMP",
    )

    private fun quote(word: String) = "'" + word.replace("'", "'\\''") + "'"

    /** Ubuntu Base asks groups about Android IDs in its interactive sudo hint. */
    @Synchronized
    fun prepareBash(rootfs: File) {
        val done = File(rootfs, ".ox-bash-initialized")
        if (done.exists()) return
        val home = File(rootfs, "root")
        val rc = File(rootfs, "etc/bash.bashrc")
        try {
            val base = rootfs.parentFile?.canonicalFile ?: return
            val root = File(base, rootfs.name)
            if (rootfs.canonicalFile != root || !home.isDirectory ||
                home.canonicalFile != File(root, "root") || !rc.isFile ||
                rc.canonicalFile != File(root, "etc/bash.bashrc") || rc.length() > 65536
            ) return
            val config = rc.readText()
            if (!config.contains(".hushlogin") || !config.contains("\$(groups)")) return
            if (!File(home, ".sudo_as_admin_successful").exists()) {
                File(home, ".hushlogin").createNewFile()
            }
            // Respect a later choice to remove the quiet-login flag.
            done.createNewFile()
        } catch (_: IOException) {
            // Read-only or customized guest homes can still open the shell.
        }
    }

    fun function(home: File): String {
        val file = quote(File(home, launcher).absolutePath)
        return """
            ubuntu() {
                if [ ! -r $file ]; then
                    echo '请先在终端设置 → Ubuntu 容器中安装 Ubuntu。' >&2
                    return 1
                fi
                /system/bin/sh $file "$@"
            }
        """.trimIndent() + "\n"
    }

    fun script(builder: ProcessBuilder): String = buildString {
        val argv = builder.command()
        require(argv.size >= 3 && argv.last() == "-i")
        appendLine("unset ENV BASH_ENV")
        for (key in runtimeKeys) {
            builder.environment()[key]?.let { appendLine("export $key=${quote(it)}") }
        }
        appendLine("if [ \"\$#\" -eq 0 ]; then")
        appendLine("  set -- ${quote(argv[argv.lastIndex - 1])} -i")
        appendLine("else")
        appendLine("  set -- /usr/bin/env -- \"\$@\"")
        appendLine("fi")
        appendLine("exec ${argv.dropLast(2).joinToString(" ", transform = ::quote)} \"\$@\"")
    }

    @Synchronized
    fun refresh(home: File, builder: ProcessBuilder?) {
        val destination = File(home, launcher)
        if (builder == null) {
            destination.delete()
            return
        }
        val stage = File.createTempFile("ubuntu-launch-", ".tmp", home)
        try {
            stage.writeText(script(builder))
            if (!stage.renameTo(destination)) throw IOException("无法更新 Ubuntu 命令")
        } finally {
            stage.delete()
        }
    }
}
