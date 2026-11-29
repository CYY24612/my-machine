#!/usr/bin/env bash
# run_buf_timing.sh —— 在 Ubuntu 虚拟机里一键跑教学波形
#
#   cd 01-cpu
#   ./tb/run_buf_timing.sh
#
# 需要: iverilog, vvp, gtkwave（sudo apt install -y iverilog gtkwave）

set -e
cd "$(dirname "$0")/.."          # 回到 01-cpu

echo "=== 1. 准备程序 ==="
cp programs/buf_demo.hex programs/prog.hex
echo "    programs/prog.hex = $(tr '\n' ' ' < programs/prog.hex)"

echo "=== 2. 编译 ==="
iverilog -o buf_timing.vvp \
    rtl/cpu.v rtl/uart_rx.v rtl/uart_tx.v rtl/in_buf.v \
    tb/buf_timing_tb.v

echo "=== 3. 仿真（生成 buf_timing.vcd）==="
vvp buf_timing.vvp

echo ""
echo "=== 4. 打开波形 ==="
if command -v gtkwave >/dev/null 2>&1; then
    gtkwave buf_timing.vcd &
    echo "    GTKWave 已启动"
else
    echo "    没装 gtkwave:  sudo apt install -y gtkwave"
    echo "    VCD 已经生成: $(pwd)/buf_timing.vcd"
fi