// syscalls.c - minimal newlib system calls for the Doom SoC.
//   stdout/stderr -> UART
//   any file whose name ends in ".wad" -> the WAD image load.py placed at 0x8800_0000
//   other files: open fails (Doom then runs without config / savegames)
//   heap: from the end of the program up to 1 MB below the stack
#include <errno.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <stdint.h>
#include "../common/soc.h"

#undef errno
extern int errno;

#define WAD_BASE  0x88000000u
#define WAD_MAGIC 0x21444157u            // "WAD!"
#define WAD_FD    3

static uint32_t wad_pos;

static int ends_with_wad(const char *n) {
    size_t l = strlen(n);
    if (l < 4) return 0;
    const char *e = n + l - 4;
    return e[0] == '.' && (e[1] | 32) == 'w' && (e[2] | 32) == 'a' && (e[3] | 32) == 'd';
}
static uint32_t wad_len(void) {
    volatile uint32_t *h = (volatile uint32_t *)WAD_BASE;
    return h[0] == WAD_MAGIC ? h[1] : 0;
}

int _open(const char *name, int flags, int mode) {
    (void)mode;
    if (ends_with_wad(name) && (flags & 3) == 0 && wad_len()) { wad_pos = 0; return WAD_FD; }
    errno = ENOENT; return -1;
}
int _close(int fd) { (void)fd; return 0; }

int _read(int fd, char *buf, int len) {
    if (fd == 0) { int c = uart_getc_nb(); if (c < 0) return 0; buf[0] = (char)c; return 1; }
    if (fd != WAD_FD) { errno = EBADF; return -1; }
    uint32_t n = wad_len() - wad_pos;
    if ((uint32_t)len < n) n = (uint32_t)len;
    memcpy(buf, (const char *)(WAD_BASE + 16 + wad_pos), n);
    wad_pos += n;
    return (int)n;
}

int _write(int fd, const char *buf, int len) {
    if (fd == 1 || fd == 2) {
        for (int i = 0; i < len; i++) { if (buf[i] == '\n') uart_putc('\r'); uart_putc(buf[i]); }
        return len;
    }
    errno = EBADF; return -1;
}

int _lseek(int fd, int off, int whence) {
    if (fd != WAD_FD) { errno = ESPIPE; return -1; }
    int32_t base = whence == 0 ? 0 : whence == 1 ? (int32_t)wad_pos : (int32_t)wad_len();
    int32_t p = base + off;
    if (p < 0 || (uint32_t)p > wad_len()) { errno = EINVAL; return -1; }
    wad_pos = (uint32_t)p;
    return p;
}

int _fstat(int fd, struct stat *st) {
    memset(st, 0, sizeof *st);
    if (fd == WAD_FD) { st->st_mode = S_IFREG; st->st_size = wad_len(); }
    else st->st_mode = S_IFCHR;
    return 0;
}
int _stat(const char *name, struct stat *st) {
    if (ends_with_wad(name) && wad_len()) { memset(st, 0, sizeof *st); st->st_mode = S_IFREG; st->st_size = wad_len(); return 0; }
    errno = ENOENT; return -1;
}
int _isatty(int fd) { return fd <= 2; }
int _access(const char *name, int mode) { (void)mode; struct stat s; return _stat(name, &s); }
int _unlink(const char *n) { (void)n; errno = ENOENT; return -1; }
int _rename(const char *a, const char *b) { (void)a; (void)b; errno = ENOENT; return -1; }
int _mkdir(const char *n, int m) { (void)n; (void)m; errno = ENOSYS; return -1; }
int mkdir(const char *n, mode_t m) { (void)n; (void)m; errno = ENOSYS; return -1; }
int _kill(int pid, int sig) { (void)pid; (void)sig; errno = EINVAL; return -1; }
int _getpid(void) { return 1; }
int _gettimeofday(struct timeval *tv, void *tz) {
    (void)tz; uint32_t us = TIMER_US;
    tv->tv_sec = us / 1000000; tv->tv_usec = us % 1000000; return 0;
}
void _exit(int code) {
    _write(1, "\n[exit]\n", 8);
    LEDS = 0xF ^ (code & 0xF);
    for (;;) ;
}

extern char _end[];          // from the linker script
extern char _heap_limit[];
static char *brk_ptr = _end;
void *_sbrk(int incr) {
    char *old = brk_ptr;
    if (brk_ptr + incr > _heap_limit) { errno = ENOMEM; return (void *)-1; }
    brk_ptr += incr;
    return old;
}
