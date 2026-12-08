/* 雅言裸机平台：x86_64、COM1 串口、静态堆与最小系统调用桩。 */
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <fcntl.h>
#include <unistd.h>

#define SERIAL_PORT 0x3F8
#define QEMU_DEBUG_EXIT_PORT 0x501
#define QEMU_EXIT_BASE 0x10

#ifndef YY_BAREMETAL_HEAP_MB
#define YY_BAREMETAL_HEAP_MB 128
#endif

#define HEAP_CAPACITY (YY_BAREMETAL_HEAP_MB * 1024u * 1024u)

static unsigned char heap_area[HEAP_CAPACITY] __attribute__((aligned(16)));
static size_t heap_used;
static int serial_ready;

static inline void port_write(uint16_t port, uint8_t value)
{
    __asm__ volatile("outb %0, %1" : : "a"(value), "Nd"(port));
}

static inline uint8_t port_read(uint16_t port)
{
    uint8_t value;
    __asm__ volatile("inb %1, %0" : "=a"(value) : "Nd"(port));
    return value;
}

static inline void port_write32(uint16_t port, uint32_t value)
{
    __asm__ volatile("outl %0, %1" : : "a"(value), "Nd"(port));
}

static void serial_init(void)
{
    port_write(SERIAL_PORT + 1, 0x00);
    port_write(SERIAL_PORT + 3, 0x80);
    port_write(SERIAL_PORT + 0, 0x01);
    port_write(SERIAL_PORT + 1, 0x00);
    port_write(SERIAL_PORT + 3, 0x03);
    port_write(SERIAL_PORT + 2, 0xC7);
    port_write(SERIAL_PORT + 4, 0x0B);
    serial_ready = 1;
}

static void serial_putc(char ch)
{
    if (!serial_ready)
        serial_init();
    while ((port_read(SERIAL_PORT + 5) & 0x20) == 0)
    {
    }
    port_write(SERIAL_PORT, (uint8_t)ch);
}

ssize_t write(int fd, const void *data, size_t length)
{
    const char *bytes = (const char *)data;
    size_t index;
    (void)fd;
    for (index = 0; index < length; index++)
        serial_putc(bytes[index]);
    return (ssize_t)length;
}

void *sbrk(ptrdiff_t increment)
{
    void *old_break;
    if (increment < 0 || heap_used + (size_t)increment > HEAP_CAPACITY)
        return (void *)-1;
    old_break = heap_area + heap_used;
    heap_used += (size_t)increment;
    return old_break;
}

void _exit(int status)
{
    if (status < 0 || status > 15)
        status = 1;
    port_write32(QEMU_DEBUG_EXIT_PORT, (uint32_t)(QEMU_EXIT_BASE + status));
    __asm__ volatile("cli");
    for (;;)
        __asm__ volatile("hlt");
}

ssize_t read(int fd, void *buffer, size_t length)
{
    (void)fd;
    (void)buffer;
    (void)length;
    return -1;
}

int close(int fd)
{
    (void)fd;
    return 0;
}

off_t lseek(int fd, off_t offset, int whence)
{
    (void)fd;
    (void)offset;
    (void)whence;
    return (off_t)-1;
}

int fstat(int fd, struct stat *status)
{
    (void)fd;
    (void)status;
    return -1;
}

int isatty(int fd)
{
    (void)fd;
    return 0;
}

int open(const char *path, int flags, ...)
{
    (void)path;
    (void)flags;
    return -1;
}

int gettimeofday(struct timeval *tv, void *tz)
{
    (void)tz;
    if (tv)
    {
        tv->tv_sec = 0;
        tv->tv_usec = 0;
    }
    return 0;
}

void yy_baremetal_finish(int status)
{
    fflush(stdout);
    fflush(stderr);
    _exit(status);
}
