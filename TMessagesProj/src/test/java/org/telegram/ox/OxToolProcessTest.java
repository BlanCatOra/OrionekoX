package org.telegram.ox;

import org.junit.Test;
import static org.junit.Assert.*;
import java.util.concurrent.TimeUnit;

public class OxToolProcessTest {
    private Process start(String script)throws Exception{return new ProcessBuilder("sh","-c",script).redirectErrorStream(true).start();}
    private OxToolResult run(String script,int limit)throws Exception{
        Process p=start(script);try{return OxToolProcess.capture(p,3000,limit,p::destroy);}finally{if(p.isAlive())p.destroyForcibly();}
    }
    @Test public void realZeroExitPreservesLiteralErrorAndWhitespace()throws Exception{
        OxToolResult r=run("printf '  error: 中文🙂\\r\\n\\n'",65536);assertEquals(OxToolResult.State.SUCCEEDED,r.state);assertEquals(Integer.valueOf(0),r.exitCode);assertEquals("  error: 中文🙂\r\n\n",r.output);
    }
    @Test public void realNonzeroExitDoesNotBorrowSuccessFromOutput()throws Exception{
        OxToolResult r=run("printf 'looks okay\\n'; exit 7",65536);assertEquals(OxToolResult.State.FAILED,r.state);assertEquals(Integer.valueOf(7),r.exitCode);assertEquals("looks okay\n",r.output);
    }
    @Test public void realQuietProcessHitsExecutionDeadlineWithoutBlockingOnRead()throws Exception{
        Process p=start("exec sleep 5");long start=System.nanoTime();
        try{
            OxToolResult r=OxToolProcess.capture(p,80,65536,p::destroy);assertEquals(OxToolResult.State.TIMED_OUT,r.state);assertEquals("",r.output);
            assertTrue((System.nanoTime()-start)/1000000<2000);assertTrue(p.waitFor(2,TimeUnit.SECONDS));
        }finally{if(p.isAlive())p.destroyForcibly();}
    }
    @Test public void utf8SplitAcrossRealWritesIsReassembled()throws Exception{
        OxToolResult r=run("printf '\\344'; sleep .03; printf '\\270\\255\\n'",65536);assertEquals("中\n",r.output);assertEquals(OxToolResult.State.SUCCEEDED,r.state);
    }
    @Test public void cappedUtf8DoesNotManufactureABrokenCharacter()throws Exception{
        OxToolResult r=run("printf '中中中'",4);assertTrue(r.outputTruncated);assertEquals("中",r.output);assertEquals(OxToolResult.State.SUCCEEDED,r.state);
    }
    @Test public void actualEmptyOutputRemainsEmpty()throws Exception{
        OxToolResult r=run("exit 0",65536);assertEquals("",r.output);assertEquals(Integer.valueOf(0),r.exitCode);assertFalse(r.outputTruncated);
    }
    @Test public void mergedStderrIsDataRatherThanAStatusPrefix()throws Exception{
        OxToolResult r=run("printf 'error: logged diagnostic' >&2; exit 0",65536);assertEquals(OxToolResult.State.SUCCEEDED,r.state);assertEquals("error: logged diagnostic",r.output);
    }
    @Test public void interruptStopsOnlyOwnedProcessAndLeavesOutcomeUnconfirmed()throws Exception{
        Process p=start("exec sleep 5");java.util.concurrent.atomic.AtomicReference<OxToolResult> result=new java.util.concurrent.atomic.AtomicReference<>();
        java.util.concurrent.CountDownLatch entered=new java.util.concurrent.CountDownLatch(1);
        Thread thread=new Thread(()->{entered.countDown();result.set(OxToolProcess.capture(p,3000,65536,p::destroy));});thread.setDaemon(true);
        try{
            thread.start();assertTrue(entered.await(2,TimeUnit.SECONDS));thread.interrupt();thread.join(2000);assertFalse(thread.isAlive());assertNotNull(result.get());assertEquals(OxToolResult.State.UNKNOWN,result.get().state);assertTrue(p.waitFor(2,TimeUnit.SECONDS));
        }finally{if(p.isAlive())p.destroyForcibly();if(thread.isAlive()){thread.interrupt();thread.join(2000);}}
    }
    @Test public void captureFailureRetainsAlreadyReadOutput()throws Exception{
        Process p=new Process(){
            boolean destroyed;int phase;
            public java.io.OutputStream getOutputStream(){return new java.io.ByteArrayOutputStream();}
            public java.io.InputStream getInputStream(){return new java.io.InputStream(){
                public int available()throws java.io.IOException{if(phase>0)throw new java.io.IOException("controlled I/O failure");return 2;}
                public int read(){return -1;}
                public int read(byte[] bytes,int offset,int length){bytes[offset]='o';bytes[offset+1]='k';phase++;return 2;}
            };}
            public java.io.InputStream getErrorStream(){return new java.io.ByteArrayInputStream(new byte[0]);}
            public int waitFor(){return 17;}public int exitValue(){if(!destroyed)throw new IllegalThreadStateException();return 17;}public void destroy(){destroyed=true;}
        };
        OxToolResult r=OxToolProcess.capture(p,1000,65536,p::destroy);assertEquals(OxToolResult.State.FAILED,r.state);assertEquals("ok",r.output);assertEquals("controlled I/O failure",r.diagnostic);
    }
}
