// buf_timing_tb.v —— 教学测试台：把 in_buf 和 out_ready 的时序画出来
//
// 跑法（在 01-cpu 目录下，Ubuntu 虚拟机）：
//     ./tb/run_buf_timing.sh
// 或手动：
//     cp programs/buf_demo.hex programs/prog.hex
//     iverilog -o buf_timing.vvp rtl/cpu.v rtl/uart_rx.v rtl/uart_tx.v rtl/in_buf.v tb/buf_timing_tb.v
//     vvp buf_timing.vvp
//     gtkwave buf_timing.vcd &
//
// 波形里重点看这几条（建议按这个顺序拖进 GTKWave）：
//     rx_line     串口线本身：起始位 + 8 个数据位 + 停止位
//     rx_valid    只有 1 拍（37ns）—— 要放大到纳秒级才看得见
//     in_valid    一直高，直到 in_ack 把它取走
//     in_ack      CPU 取走后回的 1 拍应答
//     in_data     取到的字节（0x41 = 'A'）
//     tx_busy     发一个字节要 87us（2340 拍）
//     out_ready   = !tx_busy
//     dbg_pc      连续三个 OUT 时，PC 会停在同一地址等很久
//     dbg_a       CPU 的累加器
`timescale 1ns / 1ps

module buf_timing_tb;

    localparam integer CLKS_PER_BIT = 234;      // 27 MHz / 115200
    localparam real    CLK_PERIOD   = 37.037;   // 27 MHz ~ 37ns

    reg  clk, rst;
    reg  rx_line;

    wire [7:0] rx_data;
    wire       rx_valid;

    wire [7:0] in_data;
    wire       in_valid, in_ack;

    wire [7:0] out_data;
    wire       out_valid, halted;
    wire [15:0] dbg_pc;
    wire [7:0]  dbg_a, dbg_ir;
    wire       dbg_z;

    wire tx_line, tx_busy;
    wire out_ready = ~tx_busy;

    // ---- CPU ----
    cpu dut (
        .clk(clk), .rst(rst),
        .out_ready(out_ready),
        .in_data(in_data), .in_valid(in_valid), .in_ack(in_ack),
        .out_data(out_data), .out_valid(out_valid), .halted(halted),
        .dbg_pc(dbg_pc), .dbg_a(dbg_a), .dbg_ir(dbg_ir), .dbg_z(dbg_z)
    );

    // ---- 接收器 ----
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(rst), .rx(rx_line),
        .rx_data(rx_data), .rx_valid(rx_valid)
    );

    // ---- 缓冲：这里就是"为什么需要它"的答案 ----
    in_buf u_buf (
        .clk(clk), .rst(rst),
        .src_data(rx_data), .src_valid(rx_valid),
        .out_data(in_data), .out_valid(in_valid), .out_ack(in_ack)
    );

    // ---- 发送器 ----
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(rst),
        .tx_start(out_valid), .tx_data(out_data),
        .tx(tx_line), .tx_busy(tx_busy)
    );

    // ---- 时钟 ----
    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ---- 边沿监视（所有 prev 在前，避免用前未声明）----
    time rx_rise_t = 0;
    time iv_rise_t = 0;
    time tx_rise_t = 0;
    reg prev_in_valid = 1'b0;
    reg prev_in_ack   = 1'b0;
    reg prev_tx_busy  = 1'b0;
    reg prev_rx_valid = 1'b0;

    always @(posedge clk) begin
        if (rx_valid && !prev_rx_valid) begin
            rx_rise_t = $time;
            $display("[%0t] rx_valid 拉高，rx_data = 0x%02h", $time, rx_data);
        end
        if (!rx_valid && prev_rx_valid)
            $display("[%0t] rx_valid 落下 —— 只持续了 %0t（1 个时钟周期）", $time, $time - rx_rise_t);

        if (in_valid && !prev_in_valid) begin
            iv_rise_t = $time;
            $display("[%0t] in_valid 拉高（in_buf 把字节挂住了）in_data = 0x%02h '%c'", $time, in_data, in_data);
        end
        if (!in_valid && prev_in_valid)
            $display("[%0t] in_valid 落下（被取走了）", $time);

        if (in_ack && !prev_in_ack) begin
            $display("[%0t] in_ack 拉高（CPU 把字节取走）", $time);
            $display("[%0t]          in_valid 到 in_ack 之间隔了 %0t", $time, $time - iv_rise_t);
        end

        if (tx_busy && !prev_tx_busy) begin
            tx_rise_t = $time;
            $display("[%0t] tx_busy 拉高（开始发一个字节）", $time);
        end
        if (!tx_busy && prev_tx_busy)
            $display("[%0t] tx_busy 落下 —— 这次发了 %0t", $time, $time - tx_rise_t);

        prev_in_valid <= in_valid;
        prev_in_ack   <= in_ack;
        prev_tx_busy  <= tx_busy;
        prev_rx_valid <= rx_valid;
    end

    // ---- TB 发一个字节 ----
    integer i;
    task send_byte(input [7:0] d);
        begin
            $display("[%0t] TB 开始发送 0x%02h '%c'", $time, d, d);
            rx_line = 1'b0;                              // 起始位
            repeat (CLKS_PER_BIT) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                rx_line = d[i];                          // 低位先
                repeat (CLKS_PER_BIT) @(posedge clk);
            end
            rx_line = 1'b1;                              // 停止位
            repeat (CLKS_PER_BIT) @(posedge clk);
        end
    endtask

    // ---- 主流程 ----
    initial begin
        $dumpfile("buf_timing.vcd");
        $dumpvars(0, buf_timing_tb);
        $timeformat(-9, 1, " ns", 12);      // 让 %0t 按纳秒打印，并且对齐

        rst     = 1'b1;
        rx_line = 1'b1;

        repeat (20) @(posedge clk);
        $display("");
        $display("[%0t] 复位释放：CPU 应该停在 PC=0 的 IN 上等数据", $time);
        rst = 1'b0;

        repeat (20) @(posedge clk);
        send_byte(8'h41);                   // 'A'

        repeat (CLKS_PER_BIT * 32) @(posedge clk);

        $display("");
        $display("[%0t] 结束：halted = %0d, dbg_a = 0x%02h", $time, halted, dbg_a);
        $display("");
        $display("请在 GTKWave 里确认三件事：");
        $display("  1. rx_valid 是不是只有 1 拍？（放大到 ns 级才看得见）");
        $display("  2. in_valid 是不是一直高，直到 in_ack 出现？");
        $display("  3. dbg_pc 停在 OUT 上时，是不是正好是 tx_busy 高的那 87us？");
        $finish;
    end

endmodule