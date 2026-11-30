package io.github.blancatora.orionekox.runtime

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OxWorkspaceFileDocumentTest {
    @Test
    fun preservesLegacyOfficeOriginals() {
        for (name in listOf("Review.PPT", "Operations.DOC", "Register.xls")) {
            assertTrue(name, OxWorkspaceFileDocument.supportsOriginal(name))
        }
        assertFalse(OxWorkspaceFileDocument.supportsOriginal("Review.ppt.txt"))
    }

    @Test
    fun recognizesArchiveSuffixesForOriginalImport() {
        for (name in listOf(
            "examples.zip", "examples.tar", "examples.TAR.GZ", "examples.tgz",
            "examples.TAR.XZ", "examples.txz", "examples.tar.bz2", "examples.TBZ",
            "examples.tbz2", "examples.7z", "examples.RAR",
        )) {
            assertTrue(name, OxWorkspaceFileDocument.supportsOriginal(name))
        }
        assertFalse(OxWorkspaceFileDocument.supportsOriginal("notes.xz"))
        assertFalse(OxWorkspaceFileDocument.supportsOriginal("notes.bz2"))
        assertFalse(OxWorkspaceFileDocument.supportsOriginal("examples.tar.gz.txt"))
    }
}
