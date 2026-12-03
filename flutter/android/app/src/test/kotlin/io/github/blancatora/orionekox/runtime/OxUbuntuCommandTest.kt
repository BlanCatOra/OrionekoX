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
}
