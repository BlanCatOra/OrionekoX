package org.telegram.ox;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;

/** Captures one owned non-interactive process with merged stderr, without a blocking reader thread. */
public final class OxToolProcess {
    private OxToolProcess(){}
    private static final class Capture {
        final ByteArrayOutputStream bytes=new ByteArrayOutputStream();final int limit;boolean truncated;
        Capture(int limit){this.limit=limit;}
        int drain(InputStream in,int budget)throws java.io.IOException{
            byte[] buffer=new byte[4096];int total=0;
            while(total<budget){
                int ready=in.available();if(ready<=0)break;
                int n=in.read(buffer,0,Math.min(buffer.length,Math.min(ready,budget-total)));if(n<0)break;
                if(n==0)break;total+=n;int keep=Math.min(n,Math.max(0,limit-bytes.size()));
                if(keep>0)bytes.write(buffer,0,keep);if(keep<n)truncated=true;
            }
            return total;
        }
        String text(){
            byte[] raw=bytes.toByteArray();CharBuffer chars=CharBuffer.allocate(raw.length+4);
            java.nio.charset.CharsetDecoder decoder=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPLACE).onUnmappableCharacter(CodingErrorAction.REPLACE);
            decoder.decode(ByteBuffer.wrap(raw),chars,!truncated);if(!truncated)decoder.flush(chars);chars.flip();return chars.toString();
        }
        OxToolResult result(OxToolResult.State state,String source,Integer exit,String diagnostic){return OxToolResult.of(state,text(),source).processDetails(exit,truncated,diagnostic);}
    }
    private static Integer exit(Process process){try{return process.exitValue();}catch(IllegalThreadStateException running){return null;}}
    private static void terminate(Runnable owner){try{owner.run();}catch(RuntimeException ignored){/* A deadline never promises the remote side effect was rolled back. */}}
    public static OxToolResult capture(Process process,long timeoutMillis,int byteLimit,Runnable terminateOwned){
        if(process==null||timeoutMillis<=0||byteLimit<1||terminateOwned==null)throw new IllegalArgumentException("process capture");
        Capture capture=new Capture(byteLimit);InputStream in=process.getInputStream();long start=System.nanoTime();
        try{
            process.getOutputStream().close();
            while(true){
                if(Thread.currentThread().isInterrupted())throw new InterruptedException();
                int drained=capture.drain(in,32768);Integer code=exit(process);
                if(code!=null){
                    // A completed parent has bounded pipe residue. Do not wait on inherited
                    // pipes held indefinitely by a separately running descendant.
                    capture.drain(in,262144);if(in.available()>0)capture.truncated=true;
                    return capture.result(code==0?OxToolResult.State.SUCCEEDED:OxToolResult.State.FAILED,"process_exit",code,null);
                }
                if((System.nanoTime()-start)/1000000L>=timeoutMillis){
                    terminate(terminateOwned);return capture.result(OxToolResult.State.TIMED_OUT,"process_deadline",null,null);
                }
                if(drained==0)Thread.sleep(10);
            }
        }catch(InterruptedException interrupted){
            terminate(terminateOwned);Thread.currentThread().interrupt();return capture.result(OxToolResult.State.UNKNOWN,"process_interrupted",null,"执行线程已中断；未确认操作是否完成。");
        }catch(Exception failure){
            terminate(terminateOwned);return capture.result(OxToolResult.State.FAILED,"process_capture",exit(process),failure.getMessage()==null?failure.getClass().getSimpleName():failure.getMessage());
        }finally{
            try{in.close();}catch(Exception ignored){}
            try{process.getErrorStream().close();}catch(Exception ignored){}
        }
    }
}
