#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <unistd.h>

int enter_sandbox(void);

int main(void) {
    setenv("OX_OPERIT_TEST", "test-value", 1);
    int inherited = open("/dev/null", O_RDONLY);
    if (inherited < 3 || enter_sandbox() || getenv("OX_OPERIT_TEST")) return 1;
    char byte;
    if (read(inherited, &byte, 1) != -1 || errno != EPERM) return 2;
    if (open("/dev/null", O_RDONLY) != -1 || errno != EPERM) return 3;
    if (socket(AF_INET, SOCK_STREAM, 0) != -1 || errno != EPERM) return 4;
    pid_t child = fork();
    if (child == 0) _exit(5);
    return child == -1 && errno == EPERM ? 0 : 5;
}
