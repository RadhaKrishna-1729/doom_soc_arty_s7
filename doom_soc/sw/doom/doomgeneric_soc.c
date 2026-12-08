// doomgeneric_soc.c - doomgeneric platform layer for the RV32 Doom SoC.
//
// Build doomgeneric with  -DCMAP256 -DDOOMGENERIC_RESX=320 -DDOOMGENERIC_RESY=200
// so the engine renders 8-bit palette indices, which is exactly the hardware
// framebuffer format (320x200x8bpp at 0x2000_0000 + 256-entry palette).
//
// Input
//   BTN0 = forward (up arrow)    BTN1 = back (down arrow)
//   BTN2 = turn left             BTN3 = turn right
//   Buttons arrive through the button interrupt (press and release events).
//   Until more buttons exist, the UART terminal gives the other keys
//   (load.py --term):  Enter, Esc, space = fire, e = use, y/n, w/a/s/d, 1-7 weapons.

#include <stdint.h>
#include <string.h>
#include "doomgeneric.h"
#include "doomkeys.h"
#include "i_video.h"
#include "../common/soc.h"

// ------------------------------------------------------------ key queue ----
#define KQ_SIZE 64
static volatile uint16_t kq[KQ_SIZE];
static volatile uint32_t kq_head, kq_tail;
// UART keys have no release event; release them a little later
static uint8_t  uart_held_key;
static uint32_t uart_held_ms;

static void kq_push(int pressed, uint8_t key) {
    uint32_t n = (kq_head + 1) % KQ_SIZE;
    if (n == kq_tail) return;                      // full: drop
    kq[kq_head] = (uint16_t)((pressed << 8) | key);
    kq_head = n;
}

static const uint8_t btn_key[4] = { KEY_UPARROW, KEY_DOWNARROW, KEY_LEFTARROW, KEY_RIGHTARROW };

static uint8_t map_uart_key(int c) {
    switch (c) {
        case '\r': case '\n': return KEY_ENTER;
        case 0x1b:            return KEY_ESCAPE;
        case ' ':             return KEY_FIRE;
        case 'e':             return KEY_USE;
        case 'w':             return KEY_UPARROW;
        case 's':             return KEY_DOWNARROW;
        case 'a':             return KEY_LEFTARROW;
        case 'd':             return KEY_RIGHTARROW;
        case '\t':            return KEY_TAB;
        default:              return (c >= 0x20 && c < 0x7f) ? (uint8_t)c : 0;
    }
}

// Called from crt.S trap_entry for every interrupt.
void trap_handler(uint32_t cause, uint32_t epc) {
    (void)epc;
    if (cause != 0x8000000Bu) return;              // only external interrupts exist
    uint32_t p = IRQ_PENDING;
    IRQ_PENDING = p & 0xff;                        // W1C the button events
    for (int b = 0; b < 4; b++) {
        if (p & IRQ_BTN_PRESS(b))   kq_push(1, btn_key[b]);
        if (p & IRQ_BTN_RELEASE(b)) kq_push(0, btn_key[b]);
    }
    if (p & IRQ_UART_RX) {
        int c;
        while ((c = uart_getc_nb()) >= 0) {
            uint8_t k = map_uart_key(c);
            if (!k) continue;
            if (uart_held_key) kq_push(0, uart_held_key);
            kq_push(1, k);
            uart_held_key = k;
            uart_held_ms  = TIMER_MS;
        }
    }
}

// ------------------------------------------------------------- platform ----
void DG_Init(void) {
    // Render straight into the hardware framebuffer (no copy per frame).
    DG_ScreenBuffer = (pixel_t *)FB_BASE;
    memset((void *)FB_BASE, 0, FB_WIDTH * FB_HEIGHT);
    IRQ_PENDING = 0xff;
    IRQ_ENABLE  = 0xff | IRQ_UART_RX;
    irq_global_enable();
}

// palette_changed / colors[] come from i_video.h (CMAP256 build)
void DG_DrawFrame(void) {
    if (palette_changed) {
        palette_changed = false;
        for (int i = 0; i < 256; i++)
            PALETTE(i) = ((uint32_t)colors[i].r << 16) | ((uint32_t)colors[i].g << 8) | colors[i].b;
    }
    // If the engine kept its own buffer, copy it to the framebuffer.
    if ((uintptr_t)DG_ScreenBuffer != FB_BASE) {
        uint32_t *src = (uint32_t *)DG_ScreenBuffer, *dst = (uint32_t *)FB_BASE;
        for (int i = 0; i < FB_WIDTH * FB_HEIGHT / 4; i++) dst[i] = src[i];
    }
    LEDS = BTN_STATE;
}

void DG_SleepMs(uint32_t ms) {
    uint32_t t = TIMER_MS;
    while (TIMER_MS - t < ms) ;
}

uint32_t DG_GetTicksMs(void) { return TIMER_MS; }

int DG_GetKey(int *pressed, unsigned char *key) {
    if (uart_held_key && TIMER_MS - uart_held_ms > 150) {     // auto-release UART key
        irq_global_disable();
        kq_push(0, uart_held_key);
        uart_held_key = 0;
        irq_global_enable();
    }
    if (kq_tail == kq_head) return 0;
    uint16_t e = kq[kq_tail];
    kq_tail = (kq_tail + 1) % KQ_SIZE;
    *pressed = e >> 8;
    *key = (unsigned char)e;
    return 1;
}

void DG_SetWindowTitle(const char *title) { (void)title; }

int main(int argc, char **argv) {
    (void)argc; (void)argv;
    static char *args[] = { "doom", "-iwad", "doom1.wad", 0 };
    doomgeneric_Create(3, args);
    for (;;) doomgeneric_Tick();
}
