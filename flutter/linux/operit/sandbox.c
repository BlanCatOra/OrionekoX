#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define OFFSET(field) offsetof(struct seccomp_data, field)
#define LOAD(field) BPF_STMT(BPF_LD | BPF_W | BPF_ABS, OFFSET(field))
#define IF_EQUAL(n, yes, no) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, n, yes, no)
#define ACCEPT BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)
#define DENY BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EPERM)
#define ALLOW(name) IF_EQUAL(__NR_##name, 0, 1), ACCEPT

static int limit(int resource, rlim_t value) {
    struct rlimit setting;
    if (getrlimit(resource, &setting)) return -1;
    if (setting.rlim_cur > value) setting.rlim_cur = value;
    setting.rlim_max = setting.rlim_cur;
    return setrlimit(resource, &setting);
}

int enter_sandbox(void) {
#if !((defined(__x86_64__) && !defined(__ILP32__)) || \
      (defined(__aarch64__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__))
    return -1;
#else
#ifdef __x86_64__
    const uint32_t arch = AUDIT_ARCH_X86_64;
#else
    const uint32_t arch = AUDIT_ARCH_AARCH64;
#endif
    pid_t parent = getppid();
    if (parent == 1 || prctl(PR_SET_PDEATHSIG, SIGKILL) || getppid() != parent ||
        prctl(PR_SET_DUMPABLE, 0) || clearenv()) return -1;

#ifdef __NR_close_range
    if (syscall(__NR_close_range, 3u, ~0u, 0u) < 0)
#endif
    {
        long max = sysconf(_SC_OPEN_MAX);
        if (max < 0) return -1;
        for (int fd = 3; fd < max; ++fd) close(fd);
    }
    tzset();
    if (limit(RLIMIT_AS, 96u << 20) || limit(RLIMIT_STACK, 2u << 20) ||
        limit(RLIMIT_CPU, 2) || limit(RLIMIT_CORE, 0) || limit(RLIMIT_FSIZE, 0) ||
        limit(RLIMIT_NOFILE, 3) || limit(RLIMIT_NPROC, 0) ||
        prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) return -1;
    alarm(4);

    const struct sock_filter rules[] = {
        LOAD(arch), IF_EQUAL(arch, 1, 0), BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        LOAD(nr),
        IF_EQUAL(__NR_read, 0, 4), LOAD(args[0]), IF_EQUAL(STDIN_FILENO, 0, 1), ACCEPT, DENY,
        IF_EQUAL(__NR_write, 0, 4), LOAD(args[0]), IF_EQUAL(STDOUT_FILENO, 0, 1), ACCEPT, DENY,
        // The interpreter allocates data only. Never map files or executable pages.
        IF_EQUAL(__NR_mmap, 0, 6), LOAD(args[3]),
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, MAP_ANONYMOUS, 0, 3),
        LOAD(args[2]), BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, PROT_EXEC, 1, 0), ACCEPT, DENY,
        IF_EQUAL(__NR_mprotect, 0, 4), LOAD(args[2]),
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, PROT_EXEC, 1, 0), ACCEPT, DENY,
        ALLOW(brk), ALLOW(munmap), ALLOW(mremap), ALLOW(madvise),
        ALLOW(clock_gettime), ALLOW(gettimeofday), ALLOW(clock_nanosleep),
#ifdef __NR_nanosleep
        ALLOW(nanosleep),
#endif
        ALLOW(getrandom), ALLOW(futex), ALLOW(rt_sigreturn),
        ALLOW(exit), ALLOW(exit_group), DENY,
    };
    struct sock_fprog filter = {
        .len = (unsigned short)(sizeof(rules) / sizeof(rules[0])),
        .filter = (struct sock_filter *)rules,
    };
    return prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &filter);
#endif
}
