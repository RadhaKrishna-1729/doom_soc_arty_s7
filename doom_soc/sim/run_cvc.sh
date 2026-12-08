#!/bin/sh
# run_cvc.sh - simulate tb_soc with OSS-CVC (attributes stripped: CVC's parser
# does not accept all Verilog-2001 attribute forms).
# Usage: sim/run_cvc.sh                      (self test runs from the boot ROM)
#        DEFS=+define+DDRBOOT sim/run_cvc.sh (self test runs from DDR3 via the I-cache)
#        DEFS=+define+BOOTLOADER sim/run_cvc.sh (boot ROM receives the test over UART)
set -e
R=$(cd "$(dirname "$0")/.." && pwd)
W=${SIMDIR:-/tmp/simrun}
mkdir -p $W/src && rm -f $W/src/*.v
for f in $R/rtl/*/*.v $R/sim/tb_soc.v; do
  sed -E 's/\(\*[^*]*\*\)//g' $f > $W/src/$(basename $f)
done
cp $R/sw/test/test_rom.hex $R/sw/test/test_ddr_lines.hex $R/sim/boot_jump.hex $R/sw/boot/boot.hex $R/sw/test/demo_bytes.hex $W/
cd $W
${CVC:-cvc} +large $DEFS src/tb_soc.v src/soc_core.v $(ls src/*.v | grep -v -e tb_soc -e soc_core -e fpga_top) > compile.log 2>&1 || { cat compile.log; exit 1; }
grep -iE "error" compile.log && exit 1
./cvcsim "$@"
