# Makefile - build doomgeneric for the RV32I Doom SoC.
#
#   git clone https://github.com/ozkl/doomgeneric
#   make DOOMGENERIC=../doomgeneric/doomgeneric
#   python3 ../tools/load.py <port> doom.bin --wad doom1.wad --term
#
# Needs a bare-metal RISC-V GCC with newlib and an rv32i/ilp32 multilib, e.g.
# the xPack riscv-none-elf-gcc. (riscv64-unknown-elf-gcc works too if it was
# built with multilib support.)

CROSS       ?= riscv-none-elf-
DOOMGENERIC ?= ../../../doomgeneric/doomgeneric
CC          := $(CROSS)gcc
OBJCOPY     := $(CROSS)objcopy

ARCH    := -march=rv32i_zicsr -mabi=ilp32
CFLAGS  := $(ARCH) -O2 -g -ffunction-sections -fdata-sections \
           -DCMAP256 -DDOOMGENERIC_RESX=320 -DDOOMGENERIC_RESY=200 -DNORMALUNIX \
           -I$(DOOMGENERIC) -Wno-implicit-function-declaration
LDFLAGS := $(ARCH) -T link.ld -nostartfiles -Wl,--gc-sections -Wl,-Map,doom.map

# all engine sources except the other platform back-ends
SKIP    := doomgeneric_allegro.c doomgeneric_emscripten.c doomgeneric_linuxvt.c \
           doomgeneric_sdl.c doomgeneric_soso.c doomgeneric_sosox.c doomgeneric_win.c \
           doomgeneric_xlib.c i_sdlmusic.c i_sdlsound.c i_allegromusic.c i_allegrosound.c
ENGINE  := $(filter-out $(addprefix $(DOOMGENERIC)/,$(SKIP)),$(wildcard $(DOOMGENERIC)/*.c))
OBJS    := $(patsubst $(DOOMGENERIC)/%.c,obj/%.o,$(ENGINE)) obj/doomgeneric_soc.o obj/syscalls.o obj/crt.o

all: doom.bin

obj/%.o: $(DOOMGENERIC)/%.c | obj
	$(CC) $(CFLAGS) -c $< -o $@
obj/doomgeneric_soc.o: doomgeneric_soc.c | obj
	$(CC) $(CFLAGS) -c $< -o $@
obj/syscalls.o: syscalls.c | obj
	$(CC) $(CFLAGS) -c $< -o $@
obj/crt.o: crt0.S | obj
	$(CC) $(ARCH) -c $< -o $@
obj:
	mkdir -p obj

doom.elf: $(OBJS) link.ld
	$(CC) $(LDFLAGS) $(OBJS) -lc -lm -lgcc -o $@
	$(CROSS)size $@

doom.bin: doom.elf
	$(OBJCOPY) -O binary $< $@

clean:
	rm -rf obj doom.elf doom.bin doom.map
