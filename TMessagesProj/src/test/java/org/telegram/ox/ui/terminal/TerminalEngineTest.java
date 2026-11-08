package org.telegram.ox.ui.terminal;

import org.json.JSONObject;
import org.json.JSONException;
import org.junit.Test;
import static org.junit.Assert.*;

public class TerminalEngineTest {
    @Test public void renameDoesNotReplaceRunningSession() {
        TerminalEngine engine = new TerminalEngine(3);
        TerminalEngine.Session session = engine.get(1);
        Object process = new Object();
        int generation = engine.attachProcess(session, process, null);
        engine.rename(1, "build");
        assertSame(session, engine.get(1));
        assertSame(process, session.process);
        assertTrue(engine.isGeneration(session, generation));
        assertTrue(session.running);
    }
    @Test public void closingEarlierTabPreservesSelectedIdentityAndAsyncOutput() {
        TerminalEngine engine = new TerminalEngine(3);
        engine.switchTo(2);
        TerminalEngine.Session selected = engine.current();
        engine.attachProcess(selected, new Object(), null);
        engine.closeSession(0);
        assertSame(selected, engine.current());
        assertEquals(1, engine.currentIndex());
        assertTrue(selected.running);
        engine.append(selected, "late output");
        assertEquals("late output\n", engine.dump(1));
        assertEquals("", engine.dump(0));
    }
    @Test public void removedSessionCannotWriteIntoItsSuccessor() {
        TerminalEngine engine = new TerminalEngine(2);
        TerminalEngine.Session removed = engine.get(0);
        int generation = engine.beginCommand(removed);
        engine.closeSession(0);
        engine.append(removed, "must not appear");
        assertEquals("", engine.dump(0));
        assertFalse(engine.isGeneration(removed, generation));
    }
    @Test public void restoresNamesOrderSelectionHistoryButNotProcessesOrSecretDrafts() throws Exception {
        TerminalEngine engine = new TerminalEngine(2);
        TerminalEngine.Session session = engine.newSession(null);
        engine.rename(session.index, "server");
        engine.assignToAgent(session.index, "local-test-agent");
        engine.append(session, "real saved output");
        session.draft = "unsubmitted-sensitive-input";
        engine.attachProcess(session, new Object(), null);
        String serialized = engine.snapshot().toString();
        assertFalse(serialized.contains(session.draft));
        TerminalEngine restored = TerminalEngine.restore(new JSONObject(serialized));
        assertEquals(3, restored.count());
        assertEquals(session.id, restored.current().id);
        assertEquals("server", restored.current().name);
        assertEquals("local-test-agent", restored.current().assignedAgent);
        assertEquals("real saved output\n", restored.dump(2));
        assertFalse(restored.current().running);
        assertNull(restored.current().process);
        assertTrue(restored.current().interrupted);
    }
    @Test public void reservationCannotBeReplacedAndRestartInvalidatesOldWriter() {
        TerminalEngine engine = new TerminalEngine(1);
        TerminalEngine.Session session = engine.current();
        int token = engine.beginCommand(session);
        assertTrue(token > 0);
        assertEquals(-1, engine.beginCommand(session));
        engine.restart(0);
        assertFalse(engine.isGeneration(session, token));
        assertFalse(engine.append(session, token, "stale output"));
        assertFalse(engine.dump(0).contains("stale output"));
        int next = engine.beginCommand(session);
        engine.finishProcess(session, token);
        assertTrue(session.running);
        engine.finishProcess(session, next);
        assertFalse(session.running);
    }
    @Test public void failedStopKeepsSessionAndItsRunningState() {
        TerminalEngine engine = new TerminalEngine(2);
        TerminalEngine.Session session = engine.current();
        engine.attachProcess(session, new Object(), null);
        session.stopper = () -> false;
        assertFalse(engine.closeSession(0));
        assertSame(session, engine.current());
        assertTrue(session.running);
        assertEquals(2, engine.count());
        assertTrue(engine.dump(0).contains("未能停止"));
    }
    @Test public void defaultNamesRemainMonotonicAfterDeleteAndRestore() throws Exception {
        TerminalEngine engine = new TerminalEngine(3);
        engine.closeSession(2);
        assertEquals("TTY 4", engine.newSession(null).name);
        TerminalEngine restored = TerminalEngine.restore(engine.snapshot());
        assertEquals("TTY 5", restored.newSession(null).name);
    }
    @Test(expected = JSONException.class) public void duplicateIdentitiesAreRejected() throws Exception {
        TerminalEngine engine = new TerminalEngine(2);
        JSONObject state = engine.snapshot();
        state.getJSONArray("sessions").getJSONObject(1).put("id", engine.get(0).id);
        TerminalEngine.restore(state);
    }
    @Test public void unsupportedContainerStopCannotPretendToCloseAfterPreferencesChange() {
        TerminalEngine engine=new TerminalEngine(2);TerminalEngine.Session session=engine.current();
        int token=engine.beginCommand(session,TerminalEngine.Environment.CONTAINER,false);
        engine.interrupt(session);
        assertTrue(session.running);assertTrue(engine.isGeneration(session,token));
        assertEquals(TerminalEngine.Environment.CONTAINER,session.environment);
        assertFalse(engine.closeSession(0));
        engine.finishProcess(session,token);assertTrue(engine.closeSession(0));
    }
    @Test public void schemaTwoKeepsCapturedShellAndDirectoryAcrossRecovery() throws Exception {
        TerminalEngine engine=new TerminalEngine(1);TerminalEngine.Session session=engine.current();
        engine.beginCommand(session,TerminalEngine.Environment.HOST,true);
        session.shell="/system/bin/sh";session.directory="/tmp/中文 🐈";
        engine.history(session,session.generation,"one\n第二行\n");
        TerminalEngine restored=TerminalEngine.restore(engine.snapshot());
        assertEquals(session.directory,restored.current().directory);
        assertEquals(session.shell,restored.current().shell);
        assertEquals(TerminalEngine.Environment.HOST,restored.current().environment);
        assertTrue(restored.current().interrupted);assertFalse(restored.current().running);
        assertTrue(restored.dump(0).contains("第二行"));
    }
    @Test public void stoppedProcessCommitsDrainedOutputAndCapturedDirectoryBeforeRecovery() throws Exception {
        TerminalEngine engine=new TerminalEngine(1);TerminalEngine.Session session=engine.current();Object pty=new Object();
        int generation=engine.attachProcess(session,pty,null);
        assertTrue(engine.captureProcess(session,generation,pty,"/tmp/latest-directory","before stop\n"));
        assertTrue(engine.stopSession(session));
        // The reader finishes after the kill, with more output than the pre-stop snapshot.
        assertTrue(engine.completeProcess(session,generation,pty,null,"before stop\nlast drained bytes\n",137));
        assertEquals("before stop\nlast drained bytes\n\n[终端已停止]\n",engine.dump(0));
        assertFalse(engine.completeProcess(session,generation,pty,null,"duplicate callback",137));
        TerminalEngine restored=TerminalEngine.restore(engine.snapshot());
        assertEquals("/tmp/latest-directory",restored.current().directory);
        assertTrue(restored.current().stoppedByUser);assertFalse(restored.current().interrupted);
        assertTrue(restored.dump(0).contains("last drained bytes"));
    }
    @Test public void staleReaderCannotLabelOldProcessOutputWithNewGeneration() {
        TerminalEngine engine=new TerminalEngine(1);TerminalEngine.Session session=engine.current();Object oldPty=new Object();
        int oldGeneration=engine.attachProcess(session,oldPty,null);engine.stopSession(session);
        Object newPty=new Object();int generation=engine.attachProcess(session,newPty,null);
        assertTrue(engine.captureProcess(session,generation,newPty,"/tmp/new","new output"));
        // Models a disk worker that acquired the old PTY, then read the newer generation.
        assertFalse(engine.captureProcess(session,generation,oldPty,"/tmp/old","stale output"));
        assertFalse(engine.completeProcess(session,oldGeneration,oldPty,"/tmp/old","old exit",137));
        assertEquals("new output\n",engine.dump(0));assertEquals("/tmp/new",session.directory);
        assertTrue(session.running);assertSame(newPty,session.process);
    }
    @Test public void pendingReaderCannotReplaceExitStateWithOlderSnapshot() {
        TerminalEngine engine=new TerminalEngine(1);TerminalEngine.Session session=engine.current();Object pty=new Object();
        int generation=engine.attachProcess(session,pty,null);
        assertTrue(engine.completeProcess(session,generation,pty,"/tmp/final","final bytes",0));
        assertFalse(engine.captureProcess(session,generation,pty,"/tmp/earlier","earlier bytes"));
        assertEquals("final bytes\n[终端已退出，状态 0]\n",engine.dump(0));
        assertEquals("/tmp/final",session.directory);assertTrue(session.finished);assertFalse(session.running);
    }
    @Test public void stoppedProcessCannotDrainIntoAnExplicitlyStartedNewGeneration() {
        TerminalEngine engine=new TerminalEngine(1);TerminalEngine.Session session=engine.current();Object pty=new Object();
        int generation=engine.attachProcess(session,pty,null);engine.stopSession(session);
        int next=engine.beginCommand(session);
        engine.history(session,next,"new reserved terminal");
        assertFalse(engine.completeProcess(session,generation,pty,null,"old drained output",137));
        assertEquals("new reserved terminal\n",engine.dump(0));assertTrue(session.running);
    }
    @Test public void deletedProcessCannotCommitToTheTabThatTookItsIndex() {
        TerminalEngine engine=new TerminalEngine(2);TerminalEngine.Session removed=engine.current();Object pty=new Object();
        int generation=engine.attachProcess(removed,pty,null);assertTrue(engine.closeSession(0));
        TerminalEngine.Session successor=engine.current();
        assertFalse(engine.captureProcess(removed,generation,pty,"/tmp/deleted","stale"));
        assertFalse(engine.completeProcess(removed,generation,pty,null,"last bytes",137));
        assertEquals("",engine.dump(0));assertNotEquals(removed.id,successor.id);
    }
    @Test public void directoryOnlyCapturePreservesHistoryAndNotifiesPersistence() {
        TerminalEngine engine=new TerminalEngine(1);TerminalEngine.Session session=engine.current();Object pty=new Object();
        int generation=engine.attachProcess(session,pty,null);engine.append(session,"kept output");
        final int[] changes={0};engine.addListener(new TerminalEngine.Listener(){
            public void onOutput(int index,String line){}
            public void onSessionChanged(int index){changes[0]++;}
        });
        assertTrue(engine.captureProcess(session,generation,pty,"/tmp/just-changed",null));
        assertEquals(1,changes[0]);assertEquals("kept output\n",engine.dump(0));
        assertTrue(engine.captureProcess(session,generation,pty,"/tmp/just-changed",null));
        assertEquals(1,changes[0]);
    }
}
