package io.github.blancatora.orionekox.runtime;

import static org.junit.Assert.*;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

import android.system.ErrnoException;
import android.system.Os;

import kotlin.Unit;
import org.junit.Assume;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import org.mockito.MockedStatic;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.List;

public class OxUbuntuArchiveTest {
    @Rule public final TemporaryFolder temp = new TemporaryFolder();

    private Path archive(String format) throws Exception {
        File tar = new File("/usr/bin/tar");
        Assume.assumeTrue(tar.canExecute());
        Path source = temp.newFolder().toPath();
        Files.createDirectories(source.resolve("usr/bin"));
        Files.createDirectories(source.resolve("aliases"));
        Path tool = source.resolve("usr/bin/backend");
        Files.writeString(tool, "#!/bin/sh\nprintf 'restored tool'\n");
        assertTrue(tool.toFile().setExecutable(true));
        Files.createLink(source.resolve("aliases/tool"), tool);
        Files.createSymbolicLink(source.resolve("usr/bin/dash"), Path.of("/usr/bin/backend"));
        String longName = "package-".repeat(15);
        Files.writeString(source.resolve(longName), "PAX or GNU long name");
        File archive = temp.newFile();
        Process writer = new ProcessBuilder(tar.getPath(), "--format=" + format, "-czf", archive.getPath(),
                "-C", source.toString(), "usr/bin/backend", "aliases/tool", "usr/bin/dash", longName)
                .redirectErrorStream(true).start();
        assertEquals(new String(writer.getInputStream().readAllBytes()), 0, writer.waitFor());
        return archive.toPath();
    }

    private MockedStatic<Os> fileSystem(boolean permitHardlinks) {
        MockedStatic<Os> os = mockStatic(Os.class);
        os.when(() -> Os.chmod(anyString(), anyInt())).thenAnswer(call -> {
            File path = new File(call.getArgument(0, String.class));
            int mode = call.getArgument(1);
            assertTrue(path.setExecutable((mode & 0100) != 0));
            return null;
        });
        os.when(() -> Os.link(anyString(), anyString())).thenAnswer(call -> {
            if (!permitHardlinks) throw mock(ErrnoException.class);
            Files.createLink(Path.of(call.getArgument(1, String.class)), Path.of(call.getArgument(0, String.class)));
            return null;
        });
        os.when(() -> Os.symlink(anyString(), anyString())).thenAnswer(call -> {
            Files.createSymbolicLink(Path.of(call.getArgument(1, String.class)), Path.of(call.getArgument(0, String.class)));
            return null;
        });
        return os;
    }

    @Test public void detectsContainerHardlinkPolicyAndRemovesProbeFiles() throws Exception {
        File root = temp.newFolder();
        for (boolean permitted : List.of(true, false)) {
            try (var os = fileSystem(permitted)) {
                assertEquals(!permitted, OxUbuntuArchive.INSTANCE.needsLinkEmulation(root));
            }
            assertEquals(0, root.list().length);
        }
    }

    @Test public void readsPaxAndGnuAndRestoresAliasesAsExecutableFiles() throws Exception {
        for (String format : List.of("pax", "gnu")) {
            Path input = archive(format);
            for (boolean permitsHardlinks : List.of(false, true)) {
                Path target = temp.newFolder().toPath().resolve("rootfs");
                try (var os = fileSystem(permitsHardlinks)) {
                    OxUbuntuArchive.INSTANCE.install(input.toFile(), target.toFile(), stage -> {
                        assertFalse(target.toFile().exists());
                        return Unit.INSTANCE;
                    });
                }
                Path alias = target.resolve("aliases/tool");
                Path original = target.resolve("usr/bin/backend");
                assertTrue(Files.isSameFile(original, alias));
                assertEquals(!permitsHardlinks, Files.isSymbolicLink(alias));
                assertEquals(Path.of("backend"), Files.readSymbolicLink(target.resolve("usr/bin/dash")));
                assertEquals("PAX or GNU long name", Files.readString(target.resolve("package-".repeat(15))));
                Process command = new ProcessBuilder(alias.toString()).start();
                assertEquals("restored tool", new String(command.getInputStream().readAllBytes()));
                assertEquals(0, command.waitFor());
            }
        }
    }

    private Path writeShell(Path dir) throws IOException {
        Files.createDirectories(dir.resolve("usr/bin"));
        Path shell = Files.writeString(dir.resolve("usr/bin/dash"), "custom shell");
        assertTrue(shell.toFile().setExecutable(true));
        return shell;
    }

    @Test public void recoveryRestoresRunnableShellOverIncompleteCurrentRoot() throws Exception {
        for (boolean emptyExecutable : List.of(false, true)) {
            Path files = temp.newFolder().toPath();
            Path current = files.resolve("rootfs");
            Path broken = writeShell(current);
            if (emptyExecutable) Files.writeString(broken, "");
            else assertTrue(broken.toFile().setExecutable(false, false));
            Files.writeString(current.resolve("notes"), "unsaved work");
            Path backup = files.resolve("rootfs.previous-before");
            Path good = writeShell(backup);
            assertFalse(OxUbuntuArchive.INSTANCE.hasShell(current.toFile()));
            assertTrue(Files.isExecutable(good));
            OxUbuntuArchive.INSTANCE.recover(current.toFile());
            Path shell = current.resolve("usr/bin/dash");
            assertTrue(Files.isExecutable(shell));
            assertEquals("custom shell", Files.readString(shell));
            assertEquals("unsaved work", Files.readString(current.resolve("orionekox-recovery/notes")));
        }
    }

    @Test public void startupRollsBackInterruptedRenameAndReusesHealthyCustomRoot() throws Exception {
        Path files = temp.newFolder().toPath();
        File root = files.resolve("rootfs").toFile();
        Path previous = files.resolve("rootfs.replacing");
        writeShell(previous);
        Path stage = files.resolve("rootfs.installing");
        writeShell(stage);
        Files.writeString(stage.resolve("unpublished"), "partial install");
        OxUbuntuArchive.INSTANCE.recover(root);
        assertEquals("custom shell", Files.readString(root.toPath().resolve("usr/bin/dash")));
        assertFalse(Files.exists(stage));
        assertFalse(Files.exists(previous));
        assertFalse(Files.exists(root.toPath().resolve("unpublished")));
        OxUbuntuArchive.INSTANCE.install(new File(files.toFile(), "unused"), root,
                ignored -> { throw new AssertionError("healthy root must stay active"); });
    }

    @Test public void committedSwapMakesPreviousDataAccessibleAndRecoveryIsRepeatable() throws Exception {
        Path files = temp.newFolder().toPath();
        Path root = files.resolve("rootfs");
        writeShell(root);
        Path pending = Files.createDirectory(files.resolve("rootfs.replacing"));
        Files.writeString(pending.resolve("workspace"), "preserved");
        for (int i = 0; i < 2; i++) OxUbuntuArchive.INSTANCE.recover(root.toFile());
        assertEquals("preserved", Files.readString(root.resolve("orionekox-recovery/workspace")));
        assertFalse(Files.exists(pending));
    }

    @Test public void restoresUniqueLegacyCustomRootAndPreservesAmbiguousBackups() throws Exception {
        Path files = temp.newFolder().toPath();
        Path root = files.resolve("rootfs");
        Path old = files.resolve("rootfs.previous-first");
        writeShell(old);
        Path other = files.resolve("rootfs.previous-second");
        writeShell(other);
        assertThrows(IOException.class, () -> OxUbuntuArchive.INSTANCE.recover(root.toFile()));
        assertFalse(Files.exists(root));
        assertTrue(Files.exists(old));
        Files.delete(other.resolve("usr/bin/dash"));
        OxUbuntuArchive.INSTANCE.recover(root.toFile());
        assertEquals("custom shell", Files.readString(root.resolve("usr/bin/dash")));
        assertTrue(Files.isDirectory(root.resolve("orionekox-recovery/usr/bin")));
    }

    @Test public void rejectsLinkOutsideTheContainerBeforePublication() throws Exception {
        Assume.assumeTrue(new File("/usr/bin/tar").canExecute());
        Path parent = temp.newFolder().toPath();
        Path source = Files.createDirectory(parent.resolve("source"));
        Files.createSymbolicLink(source.resolve("shortcut"), Path.of("..", "missing"));
        File archive = temp.newFile();
        Process writer = new ProcessBuilder("/usr/bin/tar", "-czf", archive.toString(),
                "-C", source.toString(), "shortcut").start();
        assertEquals(0, writer.waitFor());
        try (var os = fileSystem(false)) {
            assertThrows(IllegalArgumentException.class, () -> OxUbuntuArchive.INSTANCE.install(archive,
                    parent.resolve("rootfs").toFile(), ignored -> { throw new AssertionError("unexpected publication"); }));
            os.verify(() -> Os.symlink(anyString(), anyString()), never());
        }
        assertFalse(Files.exists(parent.resolve("rootfs")));
        assertFalse(Files.exists(parent.resolve("rootfs.installing")));
    }

    @Test public void truncatedGzipAndRejectedInstallationPreserveThePreviousDirectory() throws Exception {
        Path input = archive("pax");
        Path root = temp.newFolder().toPath();
        Path target = Files.createDirectory(root.resolve("rootfs"));
        Path marker = Files.writeString(target.resolve("notes"), "existing");
        Path stage = root.resolve("rootfs.installing");
        Files.createDirectory(stage);
        Files.createSymbolicLink(stage.resolve("previous"), target);
        byte[] bytes = Files.readAllBytes(input);
        Path truncated = temp.newFile().toPath();
        Files.write(truncated, Arrays.copyOf(bytes, bytes.length - 7));
        try (var os = fileSystem(false)) {
            assertThrows(IOException.class, () -> OxUbuntuArchive.INSTANCE.install(truncated.toFile(),
                    target.toFile(), ignored -> { throw new AssertionError("truncated archive reached publication"); }));
            assertFalse(Files.exists(stage));
            assertEquals("existing", Files.readString(marker));
            assertThrows(IllegalStateException.class, () -> OxUbuntuArchive.INSTANCE.install(input.toFile(),
                    target.toFile(), ignored -> { throw new IllegalStateException("missing shell"); }));
            assertFalse(Files.exists(stage));
            assertEquals("existing", Files.readString(marker));
            OxUbuntuArchive.INSTANCE.install(input.toFile(), target.toFile(), ignored -> Unit.INSTANCE);
        }
        assertFalse(Files.exists(marker));
        assertEquals("existing", Files.readString(target.resolve("orionekox-recovery/notes")));

    }
}
