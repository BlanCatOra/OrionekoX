package io.github.blancatora.orionekox.runtime

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class OxUbuntuCommandTest {
    @get:Rule val temp = TemporaryFolder()

    @Test fun quotesPathsAndExportsOnlyRuntimeSettings() {
        val home = temp.newFolder("my ' files")
        val plan = ProcessBuilder("/opt/proot", "-r", home.path, "/bin/bash", "-i")
        plan.environment()["HOME"] = "/root"
        plan.environment()["PRIVATE_NOTE"] = "private_value"
        val script = OxUbuntuCommand.script(plan)
        assertTrue(script.contains("my '\\'' files"))
        assertTrue(script.contains("export HOME='/root'"))
        assertFalse(script.contains("private_value"))
        assertTrue(script.contains("/usr/bin/env -- \"\$@\""))
        val fn = OxUbuntuCommand.function(home)
        assertTrue(fn.contains("my '\\'' files"))
        assertFalse(fn.contains("exec "))
        OxUbuntuCommand.refresh(home, plan)
        assertTrue(File(home, ".ox-ubuntu.sh").readText() == script)
        OxUbuntuCommand.refresh(home, null)
        assertFalse(File(home, ".ox-ubuntu.sh").exists())
    }

    @Test fun upgradesBaseHomeOnceAndRespectsLaterRemoval() {
        val rootfs = temp.newFolder()
        val home = File(rootfs, "root").also { it.mkdir() }
        val rc = File(rootfs, "etc/bash.bashrc")
        rc.parentFile!!.mkdir()
        val hint = "[ -e ~/.hushlogin ] || echo \$(groups)"
        rc.writeText(hint)
        val quiet = File(home, ".hushlogin")
        OxUbuntuCommand.prepareBash(rootfs)
        assertTrue(quiet.isFile)
        assertTrue(quiet.delete())
        OxUbuntuCommand.prepareBash(rootfs)
        assertFalse(quiet.exists())
        assertTrue(rc.readText() == hint)
    }

    @Test fun leavesCustomScriptsAndExistingLoginPreferenceAlone() {
        val rootfs = temp.newFolder()
        val home = File(rootfs, "root").also { it.mkdir() }
        val rc = File(rootfs, "etc/bash.bashrc")
        rc.parentFile!!.mkdir()
        rc.writeText("echo welcome")
        val quiet = File(home, ".hushlogin")
        OxUbuntuCommand.prepareBash(rootfs)
        assertFalse(quiet.exists())
        rc.writeText("[ -e ~/.hushlogin ] || echo \$(groups)")
        quiet.writeText("saved")
        OxUbuntuCommand.prepareBash(rootfs)
        assertTrue(quiet.readText() == "saved")
    }
}
