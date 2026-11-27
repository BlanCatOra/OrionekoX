package io.github.blancatora.orionekox.runtime;

import static org.junit.Assert.*;
import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Locale;
import org.junit.Assume;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

public class OxContainerDiskUsageTest {
    @Rule public final TemporaryFolder temp = new TemporaryFolder();

    private static String command(String... args) {
        try {
            Process p = new ProcessBuilder(args).redirectErrorStream(true).start();
            String text = new String(p.getInputStream().readAllBytes()).trim();
            assertEquals(text, 0, p.waitFor());
            return text;
        } catch (IOException | InterruptedException e) {
            throw new AssertionError(e);
        }
    }

    private static OxContainerDiskUsage.Entry hostStat(File file) {
        String[] fields = command("stat", "-c", "%d %i %h %b %f", "--", file.getPath()).split(" ");
        int mode = Integer.parseInt(fields[4], 16);
        return new OxContainerDiskUsage.Entry(Long.parseLong(fields[0]), Long.parseLong(fields[1]),
                Long.parseLong(fields[2]), Long.parseLong(fields[3]), (mode & 0170000) == 0040000);
    }

    @Test public void matchesDuForDirectoryBlocksHardlinksSymlinksAndSparseFiles() throws Exception {
        Assume.assumeTrue(new File("/usr/bin/du").canExecute() && new File("/usr/bin/stat").canExecute());
        Path root = temp.newFolder("rootfs").toPath();
        Path nested = Files.createDirectories(root.resolve("usr/bin"));
        Path executable = Files.write(nested.resolve("tool"), new byte[9000]);
        Files.createLink(root.resolve("same-tool"), executable);
        Files.createSymbolicLink(root.resolve("bin"), Path.of("usr/bin"));
        Files.createSymbolicLink(nested.resolve("back"), root);
        Path outside = temp.newFolder("outside").toPath();
        Files.write(outside.resolve("other"), new byte[1024 * 1024]);
        Files.createSymbolicLink(root.resolve("outside"), outside);
        try (var sparse = new RandomAccessFile(root.resolve("sparse").toFile(), "rw")) {
            sparse.seek(64L * 1024 * 1024);
            sparse.write(1);
        }
        long expected = Long.parseLong(command("du", "-sx", "--block-size=1", "--", root.toString()).split("\\s+")[0]);
        var usage = OxContainerDiskUsage.INSTANCE.measure(root.toFile(), OxContainerDiskUsageTest::hostStat);
        assertTrue(usage.getComplete());
        assertEquals(expected, usage.getBytes());
        assertTrue(expected < Files.size(root.resolve("sparse")));
        assertEquals(String.format(Locale.ROOT, "%.1f KiB", expected / 1024.0), usage.label());
    }

    @Test public void distinguishesAnEmptyDirectoryFromAnUnreadableDirectory() throws Exception {
        File empty = temp.newFolder();
        File unreadable = new File(empty.toString()) {
            @Override public File[] listFiles() { return null; }
        };
        var directory = new OxContainerDiskUsage.Entry(1, 2, 2, 8, true);
        var complete = OxContainerDiskUsage.INSTANCE.measure(empty, ignored -> directory);
        var partial = OxContainerDiskUsage.INSTANCE.measure(unreadable, ignored -> directory);
        assertTrue(complete.getComplete());
        assertEquals("4.0 KiB", complete.label());
        assertFalse(partial.getComplete());
        assertEquals("至少 4.0 KiB", partial.label());
    }

    @Test public void cancellationStopsBeforeReadingAnotherEntry() throws Exception {
        Path root = temp.newFolder().toPath();
        Files.createFile(root.resolve("file"));
        try {
            assertThrows(InterruptedException.class, () -> OxContainerDiskUsage.INSTANCE.measure(root.toFile(), path -> {
                assertEquals(root.toFile(), path);
                Thread.currentThread().interrupt();
                return new OxContainerDiskUsage.Entry(1, 1, 1, 8, true);
            }));
        } finally {
            Thread.interrupted();
        }
    }

    @Test public void omitsOtherFilesystemsAndMarksUnreadableSubtrees() throws Exception {
        Path root = temp.newFolder("rootfs").toPath();
        Path mount = Files.createDirectory(root.resolve("mount"));
        Files.writeString(mount.resolve("external"), "unused");
        Path unreadable = Files.createDirectory(root.resolve("unreadable"));
        assertTrue(unreadable.toFile().setReadable(false, false));
        try {
            Assume.assumeTrue(unreadable.toFile().listFiles() == null);
            var usage = OxContainerDiskUsage.INSTANCE.measure(root.toFile(), file -> {
                if (file.toPath().startsWith(mount)) {
                    assertEquals(mount, file.toPath());
                    return new OxContainerDiskUsage.Entry(2, 10, 2, 99999, true);
                }
                return new OxContainerDiskUsage.Entry(1, file.equals(root.toFile()) ? 1 : 2, 2, 8, true);
            });
            assertFalse(usage.getComplete());
            assertEquals(8192, usage.getBytes());
            assertEquals("至少 8.0 KiB", usage.label());
        } finally {
            assertTrue(unreadable.toFile().setReadable(true, true));
        }
    }
}
