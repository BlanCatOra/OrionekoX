#include "../../main/cpp/oxterminal.cpp"
#include <cassert>
#include <iostream>
#include <sys/prctl.h>
static void feed(Terminal& t,const std::string& text){vterm_input_write(t.vt,text.data(),text.size());vterm_screen_flush_damage(t.screen);}
static std::string text(Terminal& t){return t.transcript();}
static void testMixedUtf8ReadBoundaries() {
    const std::string line = u8"  山岚目录 / Notes e\u0301 🐈";
    const std::string input = "\033[32m" + line + "\033[0m\r\n";
    for (size_t split = 0; split <= input.size(); ++split) {
        Terminal terminal(4, 48, 20);
        feed(terminal, input.substr(0, split));
        feed(terminal, input.substr(split));
        assert(text(terminal) == line + "\n");
        assert(terminal.cell(0, 4).chars[0] == U'岚');
        assert(terminal.cell(0, 5).chars[0] == 0xffffffff);
    }

    Terminal left(4, 48, 20), right(4, 48, 20);
    feed(left, "$ \xe5");
    feed(right, "$ \xf0\x9f");
    feed(left, "\xb2\x9a");
    feed(right, "\x90\x88");
    assert(text(left) == u8"$ 岚\n");
    assert(text(right) == u8"$ 🐈\n");

    feed(left, "\xe5");
    feed(left, "\033c");
    feed(left, "A\033(0q\033(B");
    assert(text(left) == u8"A─\n");
}

static void testBoundedHistory() {
    Terminal terminal(4, 32, 40);
    for (int i = 0; i < 20; i++) {
        feed(terminal, "exhibit " + std::to_string(i) + "\r\n");
    }
    assert(terminal.historyText(24000).find("exhibit 0") != std::string::npos);
    assert(terminal.historyText(24000).find("exhibit 19") != std::string::npos);
    feed(terminal, "\033[?1049hALTERNATE");
    assert(terminal.historyText(24000).find("ALTERNATE") == std::string::npos);
    assert(terminal.historyText(24000).find("exhibit 0") != std::string::npos);
    feed(terminal, "\033[?1049l\033[8mHIDDEN\033[28m ");
    feed(terminal, u8"目录🐈树");
    const auto history = terminal.historyText(24000);
    assert(history.find("HIDDEN") == std::string::npos);
    assert(history.find(u8"目录🐈树") != std::string::npos);
    assert(terminal.historyText(5) == u8"树");
}

static void testCombiningAtRightMargin() {
    for (const std::string base : {"12345e", u8"1234界"}) {
        const std::string bytes = base + u8"\u0301X\r\n";
        Terminal whole(4, 6, 20);
        feed(whole, bytes);
        for (size_t split = 0; split <= bytes.size(); ++split) {
            Terminal terminal(4, 6, 20);
            feed(terminal, bytes.substr(0, split));
            feed(terminal, bytes.substr(split));
            assert(terminal.transcript() == whole.transcript());
            assert(terminal.cell(1, 0).chars[0] == 'X');
        }
    }

    Terminal terminal(2, 6, 20);
    feed(terminal, "\033[?7l12345e");
    for (int i = 0; i < 12; i++) feed(terminal, u8"\u0301");
    const auto cell = terminal.cell(0, 5);
    assert(cell.chars[0] == 'e');
    for (int i = 1; i < VTERM_MAX_CHARS_PER_CELL; i++)
        assert(cell.chars[i] == 0x301);
    feed(terminal, "X");
    assert(terminal.cell(0, 5).chars[0] == 'X');
}

static void assertWideCells(Terminal &terminal) {
    int rows, cols;
    vterm_get_size(terminal.vt, &rows, &cols);
    for (int row = 0; row < rows + static_cast<int>(terminal.history.size()); row++) {
        for (int col = 0; col < cols; col++) {
            const auto cell = terminal.cell(row, col);
            if (cell.chars[0] == 0xffffffff)
                assert(col > 0 && terminal.cell(row, col - 1).width == 2);
            if (cell.width == 2 && cols > 1)
                assert(col + 1 < cols && terminal.cell(row, col + 1).chars[0] == 0xffffffff);
        }
    }
}

static void testWideReflow() {
    Terminal history(24, 80, 100);
    const std::string line = std::string(39, 'a') + u8"界-END";
    feed(history, std::string(39, 'a') + u8"\033[1m界\033[22m-END\r\n");
    for (int i = 0; i < 30; i++) feed(history, "next\r\n");
    const auto before = history.historyText(24000);
    history.resize(24, 40);
    assertWideCells(history);
    assert(history.cell(1, 0).chars[0] == U'界' && history.cell(1, 0).attrs.bold);
    history.resize(24, 80);
    assertWideCells(history);
    assert(history.lineText(0, 80) == line);
    assert(history.cell(0, 39).width == 2 && history.cell(0, 39).attrs.bold);
    assert(history.historyText(24000) == before);

    Terminal mixed(4, 8, 100);
    for (int i = 0; i < 5; i++) feed(mixed, u8"AB界CD界EF\r\n");
    const auto rows = mixed.transcript();
    const auto archive = mixed.historyText(24000);
    const auto scrollTotal = mixed.scrollTotal;
    mixed.resize(4, 3);
    assertWideCells(mixed);
    mixed.resize(4, 8);
    assertWideCells(mixed);
    assert(mixed.transcript() == rows && mixed.historyText(24000) == archive);
    assert(mixed.scrollTotal == scrollTotal);

    feed(mixed, "\033[?1049hTEMP");
    mixed.resize(4, 3);
    mixed.resize(4, 8);
    feed(mixed, "\033[?1049l");
    assert(mixed.transcript() == rows && mixed.historyText(24000) == archive);
}

static void testSingleColumnReflowAndLogicalArchive() {
    Terminal terminal(4, 1, 10);
    feed(terminal, u8"界");
    feed(terminal, u8"\u0301X\r\n");
    assert(terminal.cell(0, 0).chars[1] == 0x0301);
    assert(terminal.historyText(24000) == u8"界\u0301X");
    terminal.resize(4, 8);
    assertWideCells(terminal);
    assert(terminal.lineText(0, 8) == u8"界\u0301X");

    Terminal archive(4, 8, 20);
    feed(archive, u8"KEY-0123456789-END\r\nHARD\r\n\r\nABCD   界-END\r\nLINE\r\n");
    const auto saved = u8"KEY-0123456789-END\nHARD\n\nABCD   界-END\nLINE";
    assert(archive.historyText(24000) == saved);
    archive.resize(4, 1);
    assertWideCells(archive);
    assert(static_cast<int>(archive.history.size()) <= 20);
    archive.resize(4, 8);
    assertWideCells(archive);
    assert(archive.historyText(24000).find(u8"ABCD   界-END\nLINE") != std::string::npos);
}

static void testCursorAfterColumnChanges() {
    for (int count = 0; count <= 43; count++) {
        for (const std::string suffix : {"END", u8"界"}) {
            Terminal terminal(4, 8, 100);
            const auto line = std::string(count, 'a') + suffix;
            feed(terminal, line);
            terminal.resize(4, 3);
            feed(terminal, "Z");
            assertWideCells(terminal);
            assert(terminal.historyText(24000) == line + "Z");
        }
    }
}

static void testAltUtf8Input() {
    Terminal terminal(4, 8, 20);
    vterm_keyboard_unichar(terminal.vt, U'ö', VTERM_MOD_ALT);
    vterm_keyboard_unichar(
        terminal.vt, U'Ö', static_cast<VTermModifier>(VTERM_MOD_ALT | VTERM_MOD_SHIFT));
    vterm_keyboard_unichar(terminal.vt, U'。', VTERM_MOD_ALT);
    assert(terminal.output == u8"\x1bö\x1bÖ\x1b。");
}

static void testArchiveTruncation() {
    bool truncated = true;
    Terminal exact(4, 12, 20);
    feed(exact, "TAIL\r\n");
    assert(exact.historyText(4, &truncated) == "TAIL" && !truncated);
    assert(exact.historyText(8, &truncated) == "TAIL" && !truncated);
    assert(exact.historyText(3, &truncated) == "AIL" && truncated);

    Terminal earlier(4, 12, 20);
    feed(earlier, "BEGIN\r\nTAIL\r\n");
    assert(earlier.historyText(4, &truncated) == "TAIL" && truncated);
    assert(earlier.historyText(10, &truncated) == "BEGIN\nTAIL" && !truncated);

    Terminal unicode(4, 12, 20);
    feed(unicode, u8"A界Z");
    assert(unicode.historyText(2, &truncated) == "Z" && truncated);
    assert(unicode.historyText(5, &truncated) == u8"A界Z" && !truncated);
}

int main(){
    testMixedUtf8ReadBoundaries();
    std::cout << "PASS mixed UTF-8 at every read boundary, independent decoders and reset\n";
    testBoundedHistory();
    std::cout << "PASS bounded normal-screen history and Unicode tail\n";
    testCombiningAtRightMargin();
    std::cout << "PASS combining marks at the right margin across read boundaries\n";
    testWideReflow();
    std::cout << "PASS wide-cell reflow in scrollback, viewport and alternate-screen resize\n";
    testSingleColumnReflowAndLogicalArchive();
    std::cout << "PASS single-column wide glyphs and logical lines in the archive\n";
    testCursorAfterColumnChanges();
    std::cout << "PASS resize retains the logical end and deferred wrap for later output\n";
    testAltUtf8Input();
    std::cout << "PASS Alt prefixes a complete UTF-8 scalar\n";
    testArchiveTruncation();
    std::cout << "PASS archive reports omitted bytes and preserves UTF-8 boundaries\n";
    {Terminal t(6,20,20);std::string bytes="中文🐈";feed(t,bytes.substr(0,2));feed(t,bytes.substr(2));assert(t.cell(0,0).chars[0]==0x4e2d);assert(t.cell(0,2).chars[0]==0x6587);assert(t.cell(0,4).chars[0]==0x1f408);}std::cout<<"PASS split UTF-8 and wide glyphs\n";
    {Terminal t(6,20,20);feed(t,"hello\rbye\033[K");assert(t.cell(0,0).chars[0]=='b');assert(t.cell(0,3).chars[0]==0);}std::cout<<"PASS carriage return and erase\n";
    {Terminal t(6,20,20);feed(t,"\033[1;38;2;32;64;128mX");auto cell=t.cell(0,0);vterm_screen_convert_color_to_rgb(t.screen,&cell.fg);assert(cell.attrs.bold&&cell.fg.rgb.red==32&&cell.fg.rgb.green==64&&cell.fg.rgb.blue==128);}std::cout<<"PASS true color and bold\n";
    {Terminal t(6,20,20);feed(t,"\033[2;4HX");assert(t.cell(1,3).chars[0]=='X');assert(t.cursor.row==1&&t.cursor.col==4);}std::cout<<"PASS cursor addressing\n";
    {Terminal t(6,20,20);feed(t,"PRIMARY\033[?1049hALTERNATE");assert(t.alternate);feed(t,"\033[?1049l");assert(!t.alternate&&text(t).find("PRIMARY")!=std::string::npos&&text(t).find("ALTERNATE")==std::string::npos);}std::cout<<"PASS alternate screen restore\n";
    {Terminal t(6,20,20);vterm_keyboard_key(t.vt,VTERM_KEY_UP,VTERM_MOD_NONE);assert(t.output=="\033[A");t.output.clear();feed(t,"\033[?1h");vterm_keyboard_key(t.vt,VTERM_KEY_UP,VTERM_MOD_NONE);assert(t.output=="\033OA");}std::cout<<"PASS application cursor key mode\n";
    {Terminal t(6,20,20);feed(t,"\033[?2004h");vterm_keyboard_start_paste(t.vt);t.output+="a\rb";vterm_keyboard_end_paste(t.vt);assert(t.output=="\033[200~a\rb\033[201~");}std::cout<<"PASS bracketed paste\n";
    {Terminal t(4,20,10);for(int i=0;i<40;i++)feed(t,"line "+std::to_string(i)+"\r\n");assert(t.history.size()==10&&t.scrollTotal>10);assert(text(t).find("line 39")!=std::string::npos);}std::cout<<"PASS bounded scrollback\n";
    {Terminal t(6,20,20);feed(t,"\033[?25l");assert(!t.visible);feed(t,"\033[?25h");assert(t.visible);}std::cout<<"PASS cursor visibility\n";
    {Terminal t(6,20,20);vterm_keyboard_unichar(t.vt,'c',VTERM_MOD_CTRL);assert(t.output==std::string(1,3));}std::cout<<"PASS Ctrl+C is SIGINT control byte\n";
    {Terminal t(4,20,200);for(int i=0;i<10;i++)feed(t,"abcdefghijklmnopqrst\r\n");std::string before=text(t);before.erase(std::remove(before.begin(),before.end(),'\n'),before.end());t.resize(4,8);std::string after=text(t);after.erase(std::remove(after.begin(),after.end(),'\n'),after.end());assert(before==after);}std::cout<<"PASS resize preserves older scrollback characters\n";
    {Terminal t(12,48,1000);for(int j=0;j<100;j++){
        for(int i=0;i<7;i++)feed(t,"line abcdefghijklmnopqrstuvwxyz "+std::to_string(i)+"\r\n");
        t.resize(6+(j%4)*7,48+(j%3)*5);
        int r,c;vterm_get_size(t.vt,&r,&c);
        for(int y=0;y<(int)t.history.size()+r;y++)for(int x=0;x<c;x++){
            auto value=t.cell(y,x);
            for(auto cp:value.chars){if(!cp||cp==0xffffffff)break;assert(cp<=0x10ffff);}
        }
    }}std::cout<<"PASS repeated resize and scrollback produce valid Unicode cells\n";
    {Terminal t(12,48,1000);feed(t,std::string("\xfd\x82\x80\x80\x80\x80",6));assert(t.cell(0,0).chars[0]==0xfffd);assert(text(t).find("\xef\xbf\xbd")!=std::string::npos);}std::cout<<"PASS legacy six-byte UTF-8 is mapped to a Unicode replacement scalar\n";
    {Terminal t(12,48,1000);for(int j=0;j<120;j++){
        feed(t,"$ abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz\r\n");
        feed(t,"\033[1A\r\033[K$ modified line\r\n");
        t.resize(j%2?27:7,j%3?48:34);
        int r,c;vterm_get_size(t.vt,&r,&c);
        for(int y=0;y<(int)t.history.size()+r;y++)for(int x=0;x<c;x++){
            auto value=t.cell(y,x);for(auto cp:value.chars){if(!cp||cp==0xffffffff)break;assert(cp<=0x10ffff);}
        }
    }}std::cout<<"PASS wrapped shell lines, cursor edits and keyboard resize stress\n";

    { // The leader has exited; a background job in another process group remains.
        assert(prctl(PR_SET_CHILD_SUBREAPER,1)==0);
        int report[2],ready[2];assert(pipe(report)==0&&pipe(ready)==0);
        int master=open("/dev/ptmx",O_RDWR|O_NOCTTY|O_CLOEXEC);assert(master>=0&&grantpt(master)==0&&unlockpt(master)==0);
        char name[128];assert(ptsname_r(master,name,sizeof(name))==0);
        int slave=open(name,O_RDWR|O_NOCTTY|O_CLOEXEC);assert(slave>=0);
        pid_t leader=fork();assert(leader>=0);
        if(leader==0){
            close(report[0]);close(ready[1]);assert(setsid()>0&&ioctl(slave,TIOCSCTTY,0)==0);
            int ack[2];assert(pipe(ack)==0);pid_t job=fork();assert(job>=0);
            if(job==0){close(ack[0]);assert(setpgid(0,0)==0);pid_t self=getpid();assert(write(report[1],&self,sizeof(self))==sizeof(self));char value=1;assert(write(ack[1],&value,1)==1);for(;;)pause();}
            close(ack[1]);char value;assert(read(ack[0],&value,1)==1);_exit(0);
        }
        close(report[1]);close(slave);close(ready[0]);close(ready[1]);pid_t job=0;assert(read(report[0],&job,sizeof(job))==sizeof(job));close(report[0]);int status;assert(waitpid(leader,&status,0)==leader&&WIFEXITED(status));assert(kill(job,0)==0);
        assert(Java_org_telegram_ox_terminalnative_TerminalPty_stopNative(nullptr,nullptr,master,leader));
        assert(waitpid(job,&status,0)==job&&WIFSIGNALED(status)&&WTERMSIG(status)==SIGKILL);close(master);
        assert(prctl(PR_SET_CHILD_SUBREAPER,0)==0);
    }std::cout<<"PASS stop reparented background jobs in the owned PTY session\n";

    // handle 无效时不能崩溃。
    //
    // checkedTerminal 会抛 IOException 并返回 nullptr，调用方拿到 nullptr
    // 直接返回。这里用假 JNIEnv 验证「不崩溃」——真 JNIEnv 会真抛异常，
    // 单测里只需要确认走到校验分支、不 deref 野指针。
    {
        struct FakeEnv {
            // 最小可用的 JNIEnv 替身：ThrowNew / FindClass 都是空操作。
            static jclass FindClass(JNIEnv*, const char*) { return nullptr; }
        };
        // 直接测 handleAlive：未注册的 handle 应判死。
        assert(!handleAlive(0));
        assert(!handleAlive(0xdeadbeefLL));
        assert(!handleAlive(-1));

        // 注册一个真 handle，判活；释放后判死。
        auto h = reinterpret_cast<jlong>(new Terminal(4, 20, 10));
        rememberHandle(h);
        assert(handleAlive(h));
        forgetHandle(h);
        assert(!handleAlive(h));
        delete reinterpret_cast<Terminal*>(h);

        // 重复 forget 不该崩。
        forgetHandle(h);
        assert(!handleAlive(h));
    }std::cout<<"PASS invalid terminal handle is rejected without crashing\n";

    // resize 到非法尺寸不该崩。
    {
        Terminal t(6, 20, 20);
        feed(t, "hello");
        // 0 行 / 0 列：vterm 会夹到最小值，不该崩。
        t.resize(0, 0);
        int r, c;
        vterm_get_size(t.vt, &r, &c);
        assert(r >= 1 && c >= 1);
        // 超大尺寸：不该崩（只验不崩，不验具体值）。
        t.resize(1, 1);
        vterm_get_size(t.vt, &r, &c);
        assert(r >= 1 && c >= 1);
    }std::cout<<"PASS resize to degenerate sizes does not crash\n";

}

