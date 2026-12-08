// soc.h - register map of the Doom SoC (see rtl/top/soc_core.v, rtl/periph/mmio_regs.v)
#ifndef SOC_H
#define SOC_H
#include <stdint.h>

#define REG32(a) (*(volatile uint32_t *)(a))

#define BOOTROM_BASE   0x00000000u
#define MMIO_BASE      0x10000000u
#define FB_BASE        0x20000000u
#define DDR_BASE       0x80000000u
#define DDR_SIZE       0x10000000u          // 256 MB

#define UART_DATA      REG32(MMIO_BASE + 0x000)
#define UART_STATUS    REG32(MMIO_BASE + 0x004)
#define   UART_RX_AVAIL  (1u << 0)
#define   UART_TX_READY  (1u << 1)
#define BTN_STATE      REG32(MMIO_BASE + 0x010)
#define IRQ_PENDING    REG32(MMIO_BASE + 0x014)   // [3:0] press, [7:4] release, [8] uart rx
#define IRQ_ENABLE     REG32(MMIO_BASE + 0x018)
// external game buttons (5): debounced state, pending (W1C) and enable
#define EXT_STATE      REG32(MMIO_BASE + 0x050)   // [4:0] 1 = pressed
#define EXT_PENDING    REG32(MMIO_BASE + 0x054)   // [4:0] press, [9:5] release
#define EXT_ENABLE     REG32(MMIO_BASE + 0x058)
#define   EXT_PRESS(n)   (1u << (n))
#define   EXT_RELEASE(n) (1u << ((n) + 5))
#define   EXT_ALL        0x3ffu
#define   IRQ_BTN_PRESS(n)   (1u << (n))
#define   IRQ_BTN_RELEASE(n) (1u << ((n) + 4))
#define   IRQ_UART_RX        (1u << 8)
#define TIMER_US       REG32(MMIO_BASE + 0x020)
#define TIMER_MS       REG32(MMIO_BASE + 0x024)
#define VGA_STATUS     REG32(MMIO_BASE + 0x030)   // bit0 = vblank
#define VGA_FRAME      REG32(MMIO_BASE + 0x034)
#define LEDS           REG32(MMIO_BASE + 0x040)
#define PALETTE(i)     REG32(MMIO_BASE + 0x1000 + 4 * (i))   // 0x00RRGGBB

#define FB_WIDTH       320
#define FB_HEIGHT      200

// A 16 KB window at the very top of DDR is reserved: reading it evicts every
// line of the direct-mapped 16 KB D-cache, which writes back all dirty data.
#define DCACHE_FLUSH_WINDOW (DDR_BASE + DDR_SIZE - 0x4000u)

static inline void dcache_flush(void) {
    volatile uint32_t *p = (volatile uint32_t *)DCACHE_FLUSH_WINDOW;
    for (uint32_t i = 0; i < 0x4000u / 4; i += 4) (void)p[i];   // one read per 16-byte line
}

static inline void uart_putc(char c) {
    while (!(UART_STATUS & UART_TX_READY)) ;
    UART_DATA = (uint8_t)c;
}
static inline int uart_getc_nb(void) {
    return (UART_STATUS & UART_RX_AVAIL) ? (int)(UART_DATA & 0xff) : -1;
}
static inline uint8_t uart_getc(void) {
    while (!(UART_STATUS & UART_RX_AVAIL)) ;
    return (uint8_t)UART_DATA;
}

static inline void irq_global_enable(void) {
    asm volatile ("csrs mie, %0" :: "r"(1u << 11));      // MEIE
    asm volatile ("csrs mstatus, %0" :: "r"(1u << 3));   // MIE
}
static inline void irq_global_disable(void) {
    asm volatile ("csrc mstatus, %0" :: "r"(1u << 3));
}

#endif
