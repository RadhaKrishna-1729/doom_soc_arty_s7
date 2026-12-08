#!/bin/sh
# Builds test_rom.hex (simulation boot ROM) and demo.bin (load over UART).
# Works with clang (no libc needed). Run from sw/test.
set -e
CF="--target=riscv32 -march=rv32i_zicsr -mabi=ilp32 -mno-relax -O2 -ffreestanding -nostdlib -fno-builtin -Wall"
hexify() { python3 -c "
import struct,sys
d=open(sys.argv[1],'rb').read(); d+=b'\0'*((-len(d))%4)
open(sys.argv[2],'w').write(''.join('%08x\n'%w for w in struct.unpack('<%dI'%(len(d)//4),d)))" "$1" "$2"; }
for t in rom ddr; do
  clang $CF -c crt.S -o crt_$t.o
  clang $CF -c test.c -o test_$t.o
  clang $CF -c ../common/mini_libgcc.c -o lg_$t.o
  ld.lld -m elf32lriscv -T $t.ld crt_$t.o test_$t.o lg_$t.o -o test_$t.elf
done
llvm-objcopy -O binary -j .text -j .rodata test_rom.elf test_rom.bin
hexify test_rom.bin test_rom.hex
llvm-objcopy -O binary test_ddr.elf demo.bin
python3 -c "
d=open('demo.bin','rb').read(); d+=b'\0'*((-len(d))%16)
open('test_ddr_lines.hex','w').write(''.join(d[i:i+16][::-1].hex()+'\n' for i in range(0,len(d),16)))"
python3 -c "open('demo_bytes.hex','w').write(''.join('%02x\n'%b for b in open('demo.bin','rb').read()))"
llvm-size test_rom.elf test_ddr.elf
rm -f *.o test_rom.bin
