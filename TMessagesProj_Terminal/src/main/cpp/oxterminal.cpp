#include <jni.h>
#include "ox_terminal_screen.h"
#include <algorithm>
#include <array>
#include <deque>
#include <string>
#include <vector>
#include <cerrno>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <poll.h>

// Java owns each native handle and serializes access. No global terminal state.
static void fail(JNIEnv* env, const char* operation, int error = errno) {
    std::string message = std::string(operation) + ": " + strerror(error);
    env->ThrowNew(env->FindClass("java/io/IOException"), message.c_str());
}
static std::string stringFromJava(JNIEnv* env, jstring input) {
    if (!input) return {};
    const jchar* chars = env->GetStringChars(input, nullptr);
    if (!chars) return {};
    std::string out;
    int count = env->GetStringLength(input);
    for (int i = 0; i < count; i++) {
        uint32_t cp = chars[i];
        if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < count && chars[i+1] >= 0xdc00 && chars[i+1] <= 0xdfff)
            cp = 0x10000 + ((cp - 0xd800) << 10) + (chars[++i] - 0xdc00);
        else if (cp >= 0xd800 && cp <= 0xdfff) cp = 0xfffd;
        utf8(out, cp);
    }
    env->ReleaseStringChars(input, chars);
    return out;
}
static std::vector<std::string> stringsFromJava(JNIEnv* env, jobjectArray array) {
    std::vector<std::string> out;
    for (jsize i = 0; array && i < env->GetArrayLength(array); i++) {
        auto value = static_cast<jstring>(env->GetObjectArrayElement(array, i));
        out.push_back(stringFromJava(env, value));
        env->DeleteLocalRef(value);
    }
    return out;
}
static std::vector<char*> pointers(std::vector<std::string>& values) {
    std::vector<char*> out;
    for (auto& value : values) out.push_back(value.data());
    out.push_back(nullptr);
    return out;
}
extern "C" JNIEXPORT jintArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_spawnNative(
        JNIEnv* env, jclass, jstring executable, jstring directory, jobjectArray arguments,
        jobjectArray environment, jint rows, jint columns) {
    auto command = stringFromJava(env, executable), cwd = stringFromJava(env, directory);
    auto argStrings = stringsFromJava(env, arguments), envStrings = stringsFromJava(env, environment);
    auto argv = pointers(argStrings), envp = pointers(envStrings);
    if (env->ExceptionCheck()) return nullptr;
    if (command.empty() || argStrings.empty() || rows < 2 || columns < 2) { fail(env, "invalid terminal launch", EINVAL); return nullptr; }
    int master = open("/dev/ptmx", O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (master < 0) { fail(env, "open /dev/ptmx"); return nullptr; }
    char path[128];
    if (grantpt(master) || unlockpt(master) || ptsname_r(master, path, sizeof(path))) {
        int error = errno; close(master); fail(env, "prepare PTY", error); return nullptr;
    }
    int slave = open(path, O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (slave < 0) { int error=errno; close(master); fail(env,"open PTY slave",error);return nullptr; }
    termios settings{};
    if (tcgetattr(slave, &settings) < 0) { int error=errno;close(slave);close(master);fail(env,"tcgetattr",error);return nullptr; }
    settings.c_iflag |= IUTF8 | ICRNL;
    settings.c_iflag &= ~(IXON | IXOFF);
    settings.c_oflag |= OPOST | ONLCR;
    settings.c_lflag |= ISIG | ICANON | ECHO | ECHOE | ECHOK;
    settings.c_cc[VINTR]=3;settings.c_cc[VEOF]=4;settings.c_cc[VERASE]=127;settings.c_cc[VSUSP]=26;
    settings.c_cc[VMIN]=1;settings.c_cc[VTIME]=0;
    if(tcsetattr(slave,TCSANOW,&settings)<0){int error=errno;close(slave);close(master);fail(env,"set terminal mode",error);return nullptr;}
    winsize size{};size.ws_row=rows;size.ws_col=columns;
    if(ioctl(slave,TIOCSWINSZ,&size)<0){int error=errno;close(slave);close(master);fail(env,"set terminal size",error);return nullptr;}
    int errors[2];
    if (pipe2(errors, O_CLOEXEC) < 0) { int error=errno;close(slave);close(master);fail(env,"exec status pipe",error);return nullptr; }
    rlimit limit{};getrlimit(RLIMIT_NOFILE,&limit);
    int maxFd=limit.rlim_cur==RLIM_INFINITY?1048576:static_cast<int>(limit.rlim_cur);
    pid_t child=fork();
    if(child==0) {
        // Only async-signal-safe operations between fork and exec in the JVM child.
        close(errors[0]);
        sigset_t signals;sigemptyset(&signals);sigprocmask(SIG_SETMASK,&signals,nullptr);
        struct sigaction action{};action.sa_handler=SIG_DFL;sigemptyset(&action.sa_mask);
        for(int signal=1;signal<NSIG;signal++)sigaction(signal,&action,nullptr);
        int error=0;
        if(setsid()<0 || ioctl(slave,TIOCSCTTY,0)<0 || dup2(slave,0)<0 || dup2(slave,1)<0 || dup2(slave,2)<0 || chdir(cwd.c_str())<0) error=errno;
        for(int fd=3;fd<maxFd;fd++)if(fd!=errors[1])close(fd);
        if(!error) {execve(command.c_str(),argv.data(),envp.data());error=errno;}
        ssize_t ignored=write(errors[1],&error,sizeof(error));(void)ignored;_exit(127);
    }
    close(errors[1]);close(slave);
    if(child<0) {int error=errno;close(errors[0]);close(master);fail(env,"fork",error);return nullptr;}
    int error=0;ssize_t count;
    do {count=read(errors[0],&error,sizeof(error));}while(count<0 && errno==EINTR);
    close(errors[0]);
    if(count>0) {close(master);while(waitpid(child,nullptr,0)<0&&errno==EINTR){};fail(env,"start terminal",error);return nullptr;}
    jint values[2]={master,static_cast<jint>(child)};jintArray result=env->NewIntArray(2);
    if(!result){kill(-child,SIGKILL);close(master);waitpid(child,nullptr,0);return nullptr;}
    env->SetIntArrayRegion(result,0,2,values);return result;
}
extern "C" JNIEXPORT jint JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_waitNative(JNIEnv*,jclass,jint pid) {
    int status=0;pid_t result;do{result=waitpid(pid,&status,0);}while(result<0&&errno==EINTR);
    if(result<0)return -1;
    return WIFEXITED(status)?WEXITSTATUS(status):WIFSIGNALED(status)?128+WTERMSIG(status):-1;
}
extern "C" JNIEXPORT jint JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_readNative(JNIEnv* env,jclass,jint fd,jbyteArray destination){
    pollfd watch{fd,POLLIN,0};int ready;
    do{ready=poll(&watch,1,100);}while(ready<0&&errno==EINTR);
    if(ready<0){fail(env,"poll PTY");return -1;}if(!ready)return 0;
    jbyte bytes[8192];ssize_t count;
    do{count=read(fd,bytes,std::min(static_cast<int>(env->GetArrayLength(destination)),static_cast<int>(sizeof(bytes))));}while(count<0&&errno==EINTR);
    if(count<0){if(errno==EIO)return -1;fail(env,"read PTY");return -1;}
    if(!count)return -1;
    env->SetByteArrayRegion(destination,0,count,bytes);return count;
}
extern "C" JNIEXPORT void JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_sizeNative(JNIEnv* env,jclass,jint fd,jint rows,jint cols) {
    winsize size{};size.ws_row=rows;size.ws_col=cols;if(ioctl(fd,TIOCSWINSZ,&size)<0)fail(env,"resize PTY");
}
extern "C" JNIEXPORT jint JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_foregroundNative(JNIEnv*,jclass,jint fd){return tcgetpgrp(fd);}
extern "C" JNIEXPORT jboolean JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_echoNative(JNIEnv* env,jclass,jint fd){termios s{};if(tcgetattr(fd,&s)<0){fail(env,"read terminal echo mode");return true;}return (s.c_lflag&ECHO)!=0;}

// 有效 handle 集合。JNI 入口必须先校验，否则传 0 或重复 free 会 native crash。
#include <unordered_set>
#include <mutex>
static std::unordered_set<jlong> g_liveHandles;
static std::mutex g_handleMutex;
static bool handleAlive(jlong handle){
    if(handle==0)return false;
    std::lock_guard<std::mutex> lock(g_handleMutex);
    return g_liveHandles.count(handle)!=0;
}
static void forgetHandle(jlong handle){
    std::lock_guard<std::mutex> lock(g_handleMutex);
    g_liveHandles.erase(handle);
}
static void rememberHandle(jlong handle){
    std::lock_guard<std::mutex> lock(g_handleMutex);
    g_liveHandles.insert(handle);
}
// 校验失败时抛 IOException 并返回 nullptr，调用方直接 return。
static Terminal* checkedTerminal(JNIEnv* env,jlong handle,const char* operation){
    if(!handleAlive(handle)){
        std::string message=std::string(operation)+": invalid terminal handle";
        env->ThrowNew(env->FindClass("java/io/IOException"),message.c_str());
        return nullptr;
    }
    return reinterpret_cast<Terminal*>(handle);
}
static Terminal* terminal(jlong handle){return reinterpret_cast<Terminal*>(handle);}
static jbyteArray bytes(JNIEnv* env,const std::string& text){auto value=env->NewByteArray(text.size());if(value&&!text.empty())env->SetByteArrayRegion(value,0,text.size(),reinterpret_cast<const jbyte*>(text.data()));return value;}
static jbyteArray takeOutput(JNIEnv* env,Terminal* t){std::string result;result.swap(t->output);return bytes(env,result);}
extern "C" JNIEXPORT jlong JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_createScreenNative(JNIEnv*,jclass,jint rows,jint cols,jint history){auto handle=reinterpret_cast<jlong>(new Terminal(rows,cols,history));rememberHandle(handle);return handle;}
extern "C" JNIEXPORT void JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_freeScreenNative(JNIEnv* env,jclass,jlong handle){if(!handleAlive(handle)){std::string message="freeScreenNative: invalid terminal handle";env->ThrowNew(env->FindClass("java/io/IOException"),message.c_str());return;}forgetHandle(handle);delete terminal(handle);}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_feedNative(JNIEnv* env,jclass,jlong handle,jbyteArray data,jint count){auto t=checkedTerminal(env,handle,"feedNative");if(!t)return nullptr;std::vector<char> input(count);env->GetByteArrayRegion(data,0,count,reinterpret_cast<jbyte*>(input.data()));vterm_input_write(t->vt,input.data(),count);vterm_screen_flush_damage(t->screen);return takeOutput(env,t);}
extern "C" JNIEXPORT void JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_resizeScreenNative(JNIEnv* env,jclass,jlong handle,jint rows,jint cols){auto t=checkedTerminal(env,handle,"resizeScreenNative");if(!t)return;t->resize(rows,cols);}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_keyNative(JNIEnv* env,jclass,jlong handle,jint key,jint modifiers,jboolean unicode){auto t=checkedTerminal(env,handle,"keyNative");if(!t)return nullptr;if(unicode)vterm_keyboard_unichar(t->vt,key,static_cast<VTermModifier>(modifiers));else vterm_keyboard_key(t->vt,static_cast<VTermKey>(key),static_cast<VTermModifier>(modifiers));return takeOutput(env,t);}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_pasteNative(JNIEnv* env,jclass,jlong handle,jbyteArray input){auto t=checkedTerminal(env,handle,"pasteNative");if(!t)return nullptr;vterm_keyboard_start_paste(t->vt);jsize size=env->GetArrayLength(input);std::string text(size,'\0');env->GetByteArrayRegion(input,0,size,reinterpret_cast<jbyte*>(text.data()));t->output+=text;vterm_keyboard_end_paste(t->vt);return takeOutput(env,t);}
extern "C" JNIEXPORT jintArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_frameNative(JNIEnv* env,jclass,jlong handle,jint scroll){
    auto t=checkedTerminal(env,handle,"frameNative");if(!t)return nullptr;auto data=t->frame(scroll);
    auto result=env->NewIntArray(data.size());if(result)env->SetIntArrayRegion(result,0,data.size(),data.data());return result;
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_textNative(JNIEnv* env,jclass,jlong handle){
    auto t=checkedTerminal(env,handle,"textNative");if(!t)return nullptr;
    return bytes(env,t->transcript());
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_historyNative(
    JNIEnv* env, jclass, jlong handle, jint maxBytes) {
    auto terminal = checkedTerminal(env, handle, "historyNative");
    if (!terminal) return nullptr;
    return bytes(env, terminal->historyText(std::clamp(maxBytes, 0, 24000)));
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_historyArchiveNative(
    JNIEnv* env, jclass, jlong handle, jint maxBytes) {
    auto terminal = checkedTerminal(env, handle, "historyArchiveNative");
    if (!terminal) return nullptr;
    bool truncated = false;
    auto text = terminal->historyText(std::clamp(maxBytes, 0, 24000), &truncated);
    text.insert(text.begin(), truncated ? '\x01' : '\0');
    return bytes(env, text);
}

#include <dirent.h>
#include <set>
extern "C" JNIEXPORT jboolean JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_stopNative(JNIEnv*,jclass,jint fd,jint pid){
    if(pid<=1||pid==getpid())return false;
    struct Entry{int pid,parent,group,session;};std::vector<Entry> entries;
    if(DIR* proc=opendir("/proc")){
        while(auto entry=readdir(proc)){
            char* end=nullptr;long number=strtol(entry->d_name,&end,10);if(!end||*end||number<=1)continue;
            std::string path="/proc/"+std::to_string(number);struct stat info{};
            if(stat(path.c_str(),&info)||info.st_uid!=getuid())continue;
            int statFd=open((path+"/stat").c_str(),O_RDONLY|O_CLOEXEC);if(statFd<0)continue;
            char buffer[4096];ssize_t n=read(statFd,buffer,sizeof(buffer)-1);close(statFd);if(n<=0)continue;buffer[n]=0;
            char* comm=strrchr(buffer,')');char state;int parent,group,session;
            if(comm&&sscanf(comm+2,"%c %d %d %d",&state,&parent,&group,&session)==4)entries.push_back({static_cast<int>(number),parent,group,session});
        }closedir(proc);
    }
    std::set<int> descendants{pid},groups{pid};int foreground=tcgetpgrp(fd);if(foreground>1)groups.insert(foreground);
    // Background jobs may already be reparented after the session leader exits.
    // They still carry the stable SID of the PTY we created; other tabs do not.
    for(const auto& entry:entries)if(entry.session==pid){descendants.insert(entry.pid);groups.insert(entry.group);}
    bool more=true;while(more){more=false;for(const auto& entry:entries)if(descendants.count(entry.parent)&&!descendants.count(entry.pid)){descendants.insert(entry.pid);groups.insert(entry.group);more=true;}}
    bool success=true;int ownGroup=getpgrp();
    for(int group:groups)if(group>1&&group!=ownGroup&&kill(-group,SIGKILL)<0&&errno!=ESRCH)success=false;
    for(int child:descendants)if(child!=getpid()&&kill(child,SIGKILL)<0&&errno!=ESRCH)success=false;
    return success;
}
