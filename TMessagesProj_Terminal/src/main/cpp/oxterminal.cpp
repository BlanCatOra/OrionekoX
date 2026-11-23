#include <jni.h>
#include <vterm.h>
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
static uint32_t scalar(uint32_t cp) {
    return cp>0x10ffff || (cp>=0xd800&&cp<=0xdfff) ? 0xfffd : cp;
}
static void fail(JNIEnv* env, const char* operation, int error = errno) {
    std::string message = std::string(operation) + ": " + strerror(error);
    env->ThrowNew(env->FindClass("java/io/IOException"), message.c_str());
}
static void utf8(std::string& out, uint32_t ch) {
    ch=scalar(ch);
    if (ch <= 0x7f) out += char(ch);
    else if (ch <= 0x7ff) { out += char(0xc0 | (ch >> 6)); out += char(0x80 | (ch & 63)); }
    else if (ch <= 0xffff) { out += char(0xe0 | (ch >> 12)); out += char(0x80 | ((ch >> 6) & 63)); out += char(0x80 | (ch & 63)); }
    else { out += char(0xf0 | (ch >> 18)); out += char(0x80 | ((ch >> 12) & 63)); out += char(0x80 | ((ch >> 6) & 63)); out += char(0x80 | (ch & 63)); }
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

struct Terminal {
    struct HistoryRow {
        std::vector<VTermScreenCell> cells;
        bool continuation = false;
    };
    VTerm* vt;
    VTermScreen* screen;
    VTermPos cursor{};
    bool visible=true,alternate=false;
    int historyLimit,scrollTotal=0;
    std::deque<HistoryRow> history;
    std::string output;
    Terminal(int rows,int cols,int limit):historyLimit(limit){
        vt=vterm_new(rows,cols);screen=vterm_obtain_screen(vt);vterm_set_utf8(vt,1);
        vterm_output_set_callback(vt,[](const char* b,size_t n,void* u){static_cast<Terminal*>(u)->output.append(b,n);},this);
        static const VTermScreenCallbacks callbacks={
            nullptr,nullptr,
            [](VTermPos p,VTermPos,int visible,void* u){auto t=static_cast<Terminal*>(u);t->cursor=p;t->visible=visible;return 1;},
            [](VTermProp prop,VTermValue* value,void* u){auto t=static_cast<Terminal*>(u);if(prop==VTERM_PROP_CURSORVISIBLE)t->visible=value->boolean;if(prop==VTERM_PROP_ALTSCREEN)t->alternate=value->boolean;return 1;},
            nullptr,nullptr,
            [](int cols,const VTermScreenCell* cells,void* u){auto t=static_cast<Terminal*>(u);if(!t->alternate){t->history.push_back(HistoryRow{std::vector<VTermScreenCell>(cells,cells+cols),false});t->scrollTotal++;int cap=std::min(t->historyLimit,std::max(1,250000/std::max(cols,1)));while(static_cast<int>(t->history.size())>cap)t->history.pop_front();}return 1;},
            [](int cols,VTermScreenCell* cells,void* u){auto t=static_cast<Terminal*>(u);if(t->history.empty())return 0;auto row=std::move(t->history.back());t->history.pop_back();memset(cells,0,cols*sizeof(*cells));for(int i=0;i<cols;i++){cells[i].width=1;vterm_state_get_default_colors(vterm_obtain_state(t->vt),&cells[i].fg,&cells[i].bg);}std::copy_n(row.cells.begin(),std::min(cols,static_cast<int>(row.cells.size())),cells);return 1;},
            [](void* u){static_cast<Terminal*>(u)->history.clear();return 1;},
            [](int cols,const VTermScreenCell* cells,bool continuation,void* u){auto t=static_cast<Terminal*>(u);if(!t->alternate){t->history.push_back(HistoryRow{std::vector<VTermScreenCell>(cells,cells+cols),continuation});t->scrollTotal++;int cap=std::min(t->historyLimit,std::max(1,250000/std::max(cols,1)));while(static_cast<int>(t->history.size())>cap)t->history.pop_front();}return 1;}
        };
        vterm_screen_set_callbacks(screen,&callbacks,this);vterm_screen_callbacks_has_pushline4(screen);vterm_screen_enable_altscreen(screen,1);vterm_screen_enable_reflow(screen,true);
        VTermColor fg,bg;vterm_color_rgb(&fg,245,245,247);vterm_color_rgb(&bg,28,30,34);vterm_screen_set_default_colors(screen,&fg,&bg);vterm_screen_reset(screen,1);
    }
    ~Terminal(){vterm_free(vt);}
    void resize(int rows,int cols) {
        // N-02：夹到合法范围。rows/cols 为 0 会让下面的 reflow 除零
        // （col+width>cols 恒真 → current[col] 越界 → SIGFPE）。
        // 上限 1000x1000 防止恶意调用分配巨量内存。
        if(rows<1)rows=1;if(rows>1000)rows=1000;
        if(cols<1)cols=1;if(cols>1000)cols=1000;
        int oldRows,oldCols;vterm_get_size(vt,&oldRows,&oldCols);
        if(oldCols!=cols){
            std::deque<HistoryRow> reflowed;
            VTermScreenCell blank{};blank.width=1;vterm_state_get_default_colors(vterm_obtain_state(vt),&blank.fg,&blank.bg);
            size_t idx=0;
            while(idx<history.size()){
                std::vector<VTermScreenCell> logical;
                bool startCont=history[idx].continuation;
                do {
                    const auto& seg=history[idx].cells;
                    bool nextContinues=(idx+1<history.size()&&history[idx+1].continuation);
                    size_t end=seg.size();
                    if(!nextContinues){while(end&&seg[end-1].chars[0]==0)end--;}
                    for(size_t i=0;i<end;i++)logical.push_back(seg[i]);
                    idx++;
                } while(idx<history.size()&&history[idx].continuation);
                std::vector<VTermScreenCell> current(cols,blank);int col=0;bool cont=startCont;
                for(size_t i=0;i<logical.size();i++){
                    if(logical[i].chars[0]==0xffffffff)continue;
                    int width=logical[i].width==2?2:1;
                    if(col+width>cols){reflowed.push_back(HistoryRow{std::move(current),cont});current.assign(cols,blank);col=0;cont=true;}
                    current[col]=logical[i];col++;
                    if(width==2){current[col]=i+1<logical.size()?logical[i+1]:blank;current[col].chars[0]=0xffffffff;current[col].width=0;col++;}
                }
                reflowed.push_back(HistoryRow{std::move(current),cont});
            }
            history.swap(reflowed);
            int cap=std::min(historyLimit,std::max(1,250000/cols));while(static_cast<int>(history.size())>cap)history.pop_front();
        }
        vterm_set_size(vt,rows,cols);vterm_screen_flush_damage(screen);
    }
    std::string transcript(){
        int rows,cols;vterm_get_size(vt,&rows,&cols);std::string out;
        for(int r=0;r<static_cast<int>(history.size())+rows;r++){
            std::string line;int width=r<static_cast<int>(history.size())?static_cast<int>(history[r].cells.size()):cols;
            for(int c=0;c<width;c++){auto value=cell(r,c);if(value.chars[0]==0xffffffff)continue;if(value.chars[0]==0)line+=' ';else for(uint32_t cp:value.chars){if(!cp||cp==0xffffffff)break;utf8(line,cp);}}
            while(!line.empty()&&line.back()==' ')line.pop_back();out+=line;out+='\n';
        }
        while(out.size()>1&&out[out.size()-1]=='\n'&&out[out.size()-2]=='\n')out.pop_back();return out;
    }
    VTermScreenCell cell(int line,int col) {
        VTermScreenCell value{};
        value.width=1;vterm_state_get_default_colors(vterm_obtain_state(vt),&value.fg,&value.bg);
        if(line<static_cast<int>(history.size())){auto& row=history[line].cells;if(col<static_cast<int>(row.size()))value=row[col];}
        else vterm_screen_get_cell(screen,{line-static_cast<int>(history.size()),col},&value);
        // libvterm accepts historical 5/6-byte UTF-8 as well. JNI and Android
        // accept Unicode scalar values only; retain the wide-cell sentinel.
        if(value.chars[0]!=0xffffffff)for(auto& cp:value.chars){if(!cp)break;cp=scalar(cp);}
        return value;
    }
};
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
    auto t=checkedTerminal(env,handle,"frameNative");if(!t)return nullptr;int rows,cols;vterm_get_size(t->vt,&rows,&cols);scroll=t->alternate?0:std::max(0,std::min(scroll,static_cast<int>(t->history.size())));
    std::vector<jint> data(8+rows*cols*10);data[0]=rows;data[1]=cols;data[2]=t->cursor.row;data[3]=t->cursor.col;data[4]=t->visible;data[5]=t->history.size();data[6]=t->scrollTotal;data[7]=t->alternate;
    for(int r=0;r<rows;r++)for(int c=0;c<cols;c++){
        auto cell=t->cell(static_cast<int>(t->history.size())-scroll+r,c);int at=8+(r*cols+c)*10;
        for(int i=0;i<6;i++)data[at+i]=cell.chars[i];
        int flags=(cell.attrs.bold?1:0)|(cell.attrs.italic?2:0)|(cell.attrs.underline?4:0)|(cell.attrs.strike?8:0)|(cell.attrs.reverse?16:0)|(VTERM_COLOR_IS_DEFAULT_BG(&cell.bg)?64:0)|(cell.attrs.conceal?128:0);
        vterm_screen_convert_color_to_rgb(t->screen,&cell.fg);vterm_screen_convert_color_to_rgb(t->screen,&cell.bg);
        data[at+6]=0xff000000|(cell.fg.rgb.red<<16)|(cell.fg.rgb.green<<8)|cell.fg.rgb.blue;
        data[at+7]=0xff000000|(cell.bg.rgb.red<<16)|(cell.bg.rgb.green<<8)|cell.bg.rgb.blue;data[at+8]=flags;data[at+9]=cell.width;
    }
    auto result=env->NewIntArray(data.size());if(result)env->SetIntArrayRegion(result,0,data.size(),data.data());return result;
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_telegram_ox_terminalnative_TerminalPty_textNative(JNIEnv* env,jclass,jlong handle){
    auto t=checkedTerminal(env,handle,"textNative");if(!t)return nullptr;
    return bytes(env,t->transcript());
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
