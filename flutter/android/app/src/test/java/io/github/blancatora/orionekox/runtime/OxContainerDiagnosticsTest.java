package io.github.blancatora.orionekox.runtime;

import static org.junit.Assert.*;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import kotlin.Unit;
import kotlin.jvm.functions.Function0;
import kotlin.jvm.functions.Function1;
import org.junit.Test;

public class OxContainerDiagnosticsTest {
    private final BlockingQueue<Function0<Unit>> posts = new LinkedBlockingQueue<>();
    private final List<String> replies = new ArrayList<>();

    private OxContainerDiagnostics scanner(Function0<String> scan) {
        return new OxContainerDiagnostics(scan, apply -> { posts.add(apply); return Unit.INSTANCE; });
    }

    private Function1<String, Unit> recipient(String name) {
        return value -> { replies.add(name + "=" + value); return Unit.INSTANCE; };
    }

    private void pump() throws Exception {
        var callback = posts.poll(3, TimeUnit.SECONDS);
        assertNotNull(callback);
        callback.invoke();
    }

    @Test public void sharesOneWorkerAndCancelsOnlyTheDepartingOwner() throws Exception {
        CountDownLatch entered = new CountDownLatch(1), finish = new CountDownLatch(1);
        AtomicInteger starts = new AtomicInteger();
        AtomicReference<Thread> worker = new AtomicReference<>();
        var jobs = scanner(() -> {
            starts.incrementAndGet();
            worker.set(Thread.currentThread());
            entered.countDown();
            try { finish.await(); } catch (InterruptedException e) { return "interrupted"; }
            return "size";
        });
        try {
            jobs.request(10L, recipient("first"));
            assertTrue(entered.await(3, TimeUnit.SECONDS));
            assertNotSame(Thread.currentThread(), worker.get());
            jobs.request(11L, recipient("second"));
            jobs.request(null, recipient("general"));
            jobs.cancel(10);
            pump();
            assertEquals(List.of("first="), replies);
            assertTrue(worker.get().isAlive());
            finish.countDown();
            pump();
            assertEquals(List.of("first=", "second=size", "general=size"), replies);
            assertEquals(1, starts.get());
        } finally {
            finish.countDown();
            jobs.close();
        }
    }

    @Test public void lastOwnerInterruptsTraversalAndStaleCompletionCannotAnswerNewRequests() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        AtomicReference<Thread> worker = new AtomicReference<>();
        AtomicInteger starts = new AtomicInteger();
        var jobs = scanner(() -> {
            if (starts.incrementAndGet() != 1) return "new";
            worker.set(Thread.currentThread());
            entered.countDown();
            try { new CountDownLatch(1).await(); } catch (InterruptedException expected) { return "stale"; }
            return "unexpected";
        });
        jobs.request(10L, recipient("old"));
        assertTrue(entered.await(3, TimeUnit.SECONDS));
        jobs.cancel(10);
        jobs.request(11L, recipient("new"));
        for (int i = 0; i < 3; i++) pump();
        worker.get().join(1000);
        assertFalse(worker.get().isAlive());
        assertTrue(replies.containsAll(List.of("old=", "new=new")));
        assertEquals(2, replies.size());
        jobs.close();
    }

    @Test public void releaseStopsUnscopedTraversalAndRejectsLaterReads() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        AtomicReference<Thread> worker = new AtomicReference<>();
        var jobs = scanner(() -> {
            worker.set(Thread.currentThread());
            entered.countDown();
            try { new CountDownLatch(1).await(); } catch (InterruptedException expected) { return "late"; }
            return "unexpected";
        });
        jobs.request(null, recipient("pending"));
        assertTrue(entered.await(3, TimeUnit.SECONDS));
        jobs.close();
        jobs.close();
        jobs.request(null, recipient("closed"));
        for (int i = 0; i < 3; i++) pump();
        worker.get().join(1000);
        assertFalse(worker.get().isAlive());
        assertTrue(replies.containsAll(List.of("pending=", "closed=")));
        assertEquals(2, replies.size());
    }
}
