// test.c - SoC self test + interactive demo.
//
// Built two ways (see build.sh):
//   test_rom.hex : linked at 0x0 and used as the boot ROM in simulation (tb_soc.v)
//   demo.bin     : linked at 0x8000_0000, loaded over UART on the real board
//
// Self test: DDR3 through the D-cache (incl. evictions + byte/half accesses),
// framebuffer, timers, CSRs, button interrupt. Prints PASS / FAIL on the UART.
// Demo: palette + test pattern on VGA, a square moved by the 4 buttons via
// interrupts, LEDs show the debounced buttons.
#include "../common/soc.h"

static void puts_(const char *s) { while (*s) uart_putc(*s++); }
static void puthex(uint32_t v) {
    for (int i = 7; i >= 0; i--) uart_putc("0123456789abcdef"[(v >> (4 * i)) & 15]);
}

static int errors;
static void check(int id, uint32_t got, uint32_t exp) {
    if (got != exp) {
        errors++;
        puts_("FAIL "); puthex(id); puts_(" got "); puthex(got); puts_(" exp "); puthex(exp); puts_("\r\n");
    }
}

// ---------------------------------------------------------------- IRQ ----
static volatile uint32_t irq_count, btn_events, last_cause, last_pend;

void trap_handler(uint32_t cause, uint32_t epc) {
    (void)epc;
    last_cause = cause;
    if (cause == 0x8000000Bu) {
        uint32_t p = IRQ_PENDING;
        last_pend = p;
        IRQ_PENDING = p & 0xff;          // W1C button bits
        irq_count++;
        btn_events |= p;
        if (p & IRQ_UART_RX) (void)UART_DATA;
    }
}

// ---------------------------------------------------------------- tests --
static void test_alu(void) {
    volatile int32_t a = -7, b = 3;
    volatile uint32_t ua = 0xF0000000u;
    check(0x101, (uint32_t)(a + b), (uint32_t)-4);
    check(0x102, (uint32_t)(a - b), (uint32_t)-10);
    check(0x103, (uint32_t)(a < b), 1);
    check(0x104, (uint32_t)((uint32_t)a < (uint32_t)b), 0);
    check(0x105, (uint32_t)(a >> 1), (uint32_t)-4);
    check(0x106, ua >> 4, 0x0F000000u);
    check(0x107, ua << 1, 0xE0000000u);
    check(0x108, (uint32_t)(a ^ b), (uint32_t)(-7 ^ 3));
    volatile int32_t m = 1234, n = -56;
    check(0x109, (uint32_t)(m * n), (uint32_t)(-69104));      // libgcc __mulsi3
    check(0x10a, (uint32_t)(m / 7), 176);                     // libgcc __divsi3
}

static uint32_t lfsr(uint32_t x) { return (x >> 1) ^ (-(x & 1u) & 0xD0000001u); }

static void test_ddr(void) {
    // 64 KB of words = 4x the D-cache: forces write-backs and refills
    volatile uint32_t *d = (volatile uint32_t *)(DDR_BASE + 0x00100000u);
    uint32_t x = 0x12345678u;
    for (int i = 0; i < 16384; i++) { d[i] = x; x = lfsr(x); }
    x = 0x12345678u;
    int bad = 0;
    for (int i = 0; i < 16384; i++) { if (d[i] != x) { if (!bad) check(0x201, d[i], x); bad++; } x = lfsr(x); }
    check(0x202, (uint32_t)bad, 0);

    // byte / half-word lanes
    volatile uint32_t *w = (volatile uint32_t *)(DDR_BASE + 0x00200000u);
    volatile uint8_t  *b = (volatile uint8_t  *)w;
    volatile uint16_t *h = (volatile uint16_t *)w;
    volatile int8_t   *sb = (volatile int8_t *)w;
    volatile int16_t  *sh = (volatile int16_t *)w;
    w[0] = 0; w[1] = 0;
    b[0] = 0x11; b[1] = 0x22; b[2] = 0x83; b[3] = 0x44;
    check(0x203, w[0], 0x44832211u);
    h[2] = 0xBEEF; h[3] = 0x1234;
    check(0x204, w[1], 0x1234BEEFu);
    check(0x205, (uint32_t)sb[2], 0xFFFFFF83u);
    check(0x206, (uint32_t)b[2], 0x83u);
    check(0x207, (uint32_t)sh[2], 0xFFFFBEEFu);
    check(0x208, (uint32_t)h[3], 0x1234u);

    // the write-back must really reach DRAM: flush, then read again
    dcache_flush();
    check(0x209, w[0], 0x44832211u);
    check(0x20a, d[16383] != 0 ? 1u : 0u, 1u);
}

static void test_fb(void) {
    volatile uint32_t *fb = (volatile uint32_t *)FB_BASE;
    volatile uint8_t  *fb8 = (volatile uint8_t *)FB_BASE;
    fb[0] = 0xA5A5A5A5u; fb[15999] = 0x01020304u;
    check(0x301, fb[0], 0xA5A5A5A5u);
    check(0x302, fb[15999], 0x01020304u);
    fb8[1] = 0x77;
    check(0x303, fb[0], 0xA5A577A5u);
}

static void test_timer_csr(void) {
    uint32_t t0 = TIMER_US;
    uint32_t c0, c1, s;
    asm volatile ("csrr %0, mcycle" : "=r"(c0));
    for (volatile int i = 0; i < 300; i++) ;
    asm volatile ("csrr %0, mcycle" : "=r"(c1));
    check(0x401, TIMER_US != t0, 1);
    check(0x402, c1 > c0, 1);
    asm volatile ("csrw mscratch, %1; csrr %0, mscratch" : "=r"(s) : "r"(0xCAFEF00Du));
    check(0x403, s, 0xCAFEF00Du);
    asm volatile ("csrsi mscratch, 3; csrr %0, mscratch" : "=r"(s));
    check(0x404, s, 0xCAFEF00Fu);
    asm volatile ("csrci mscratch, 1; csrr %0, mscratch" : "=r"(s));
    check(0x405, s, 0xCAFEF00Eu);
}

static void test_irq(void) {
    IRQ_PENDING = 0xff;
    IRQ_ENABLE  = IRQ_BTN_PRESS(0) | IRQ_BTN_RELEASE(0);
    irq_global_enable();
    puts_("press BTN0\r\n");
    uint32_t t = TIMER_MS;
    while (!(btn_events & IRQ_BTN_PRESS(0)) && (TIMER_MS - t) < 20000) ;
    check(0x501, (btn_events & IRQ_BTN_PRESS(0)) ? 1u : 0u, 1u);
    check(0x502, last_cause, 0x8000000Bu);
}

// ---------------------------------------------------------------- demo ---
static void draw_rect(int x0, int y0, int w, int h, uint8_t c) {
    volatile uint8_t *fb = (volatile uint8_t *)FB_BASE;
    for (int y = y0; y < y0 + h; y++)
        for (int x = x0; x < x0 + w; x++)
            if (x >= 0 && x < FB_WIDTH && y >= 0 && y < FB_HEIGHT) fb[y * FB_WIDTH + x] = c;
}

static void demo(void) {
    // palette: 0 = black, 1..255 = rainbow-ish ramp
    for (int i = 0; i < 256; i++) {
        uint32_t r = (i & 0xE0), g = (i & 0x1C) << 3, bb = (i & 0x03) << 6;
        PALETTE(i) = (r << 16) | (g << 8) | bb;
    }
    volatile uint32_t *fb = (volatile uint32_t *)FB_BASE;
    for (int y = 0; y < FB_HEIGHT; y++)
        for (int x = 0; x < FB_WIDTH / 4; x++)
            fb[y * 80 + x] = 0x01010101u * (uint32_t)((y * 256 / FB_HEIGHT) & 0xff);
    IRQ_ENABLE = 0xff | IRQ_UART_RX;
    irq_global_enable();
    int x = 150, y = 90;
    for (;;) {
        uint32_t s = BTN_STATE;                  // BTN0 up, BTN1 down, BTN2 left, BTN3 right
        LEDS = s;
        int nx = x + ((s >> 3) & 1) - ((s >> 2) & 1);
        int ny = y + ((s >> 1) & 1) - (s & 1);
        while (!(VGA_STATUS & 1)) ;              // wait for vblank
        if (nx != x || ny != y) { draw_rect(x, y, 20, 20, 0); x = nx; y = ny; }
        draw_rect(x, y, 20, 20, 0xFF);
        while (VGA_STATUS & 1) ;
    }
}

int main(void) {
    puts_("\r\nSoC self test\r\n");
    // Interrupts stay enabled for all tests below: in simulation the testbench
    // toggles BTN0 every few microseconds, so the handler keeps interrupting the
    // ALU / DDR / CSR code. Any non-precise interrupt shows up as a FAIL.
    IRQ_PENDING = 0xff;
    IRQ_ENABLE  = IRQ_BTN_PRESS(0) | IRQ_BTN_RELEASE(0);
    irq_global_enable();
    test_alu();
    test_fb();
    test_timer_csr();
    test_ddr();
    test_irq();
    puts_("interrupts taken: "); puthex(irq_count); puts_("\r\n");
    puts_(errors ? "FAIL\r\n" : "PASS\r\n");
    LEDS = errors ? 0x5 : 0xA;
    demo();
    return 0;
}
