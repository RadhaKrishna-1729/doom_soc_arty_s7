// boot.c - UART boot loader in the 16 KB boot ROM.
//
// Protocol (host side: sw/tools/load.py), all integers little-endian:
//   'L' addr:u32 len:u32 data[len]  -> store bytes, reply 'K' sum:u32 (byte sum)
//   'R' addr:u32 len:u32            -> reply data[len]
//   'J' addr:u32                    -> flush D-cache, reply 'K', jump to addr
//   'P'                             -> reply 'K' (ping)
// The UART runs at 1 Mbaud (exact with a 100 MHz clock).
#include "../common/soc.h"

static void puts_(const char *s) { while (*s) uart_putc(*s++); }

static uint32_t get32(void) {
    uint32_t v = 0;
    for (int i = 0; i < 4; i++) v |= (uint32_t)uart_getc() << (8 * i);
    return v;
}
static void put32(uint32_t v) {
    for (int i = 0; i < 4; i++) uart_putc((char)(v >> (8 * i)));
}

int main(void) {
    LEDS = 0x1;
    puts_("\r\nRV32 Doom SoC boot ROM. Waiting for loader...\r\n");
    for (;;) {
        uint8_t c = uart_getc();
        if (c == 'P') {
            uart_putc('K');
        } else if (c == 'L') {
            volatile uint8_t *p = (volatile uint8_t *)get32();
            uint32_t n = get32(), sum = 0;
            for (uint32_t i = 0; i < n; i++) { uint8_t b = uart_getc(); p[i] = b; sum += b; }
            uart_putc('K'); put32(sum);
            LEDS = LEDS ^ 0x2;
        } else if (c == 'R') {
            volatile uint8_t *p = (volatile uint8_t *)get32();
            uint32_t n = get32();
            for (uint32_t i = 0; i < n; i++) uart_putc((char)p[i]);
        } else if (c == 'J') {
            uint32_t a = get32();
            dcache_flush();               // make the program visible to the I-cache
            uart_putc('K');
            while (!(UART_STATUS & UART_TX_READY)) ;
            LEDS = 0x4;
            ((void (*)(void))a)();
        }
    }
}
