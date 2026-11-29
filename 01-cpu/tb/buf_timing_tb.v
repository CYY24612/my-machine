// buf_timing_tb.v —— 教学测试台：把 in_buf 和 out_ready 的时序画出来
//
// 跑法（在 01-cpu 目录下）：
//     cp programs/buf_demo.hex programs/prog.hex
//     iverilog -o buf_timing.vvp rtl/cpu.v rtl/uart_rx.v rtl/uart_tx.v rtl/in_buf.v tb/buf_timing_tb.v
//     vvp buf_timing.vvp
//     gtkwave buf_timing.vcd &
//
// 波形里重点看这几条（从上到下建议顺序）：
//     rx_line     串口线本身：起始位 + 8 个数据位 + 停止位
//     rx_valid    ★ 只有 1 拍（37ns）—— 放到最大才看得见
//     in_valid    ★ 一直高，直到 in_ack
//     in_ack      ★ CPU 取走后给的 1 拍应答
//     in_data     取到的字节（0x41 = 'A'）
//     tx_busy     发一个字节要 87us（2340 拍）
//     out_ready   = !tx_busy
//     dbg_pc      连续三个 OUT 时，PC 会停在同一地址等很久
//     dbg_a       CPU 的累加器
`timescale 1ns / 1ps

module buf_timing_tb;

    localparam integer CLKS_PER_BIT = 234;      // 27 MHz / 115200
    localparam real    CLK_PERIOD   = 37.037;   // 27 MHz

    reg  clk, rst;
    reg  rx_line;

    wire [7:0] rx_data;
    wire       rx_valid;

    wire [7:0] in_data;
    wire       in_valid, in_ack;

    wire [7:0] out_data;
    wire       out_valid, halted;
    wire [7:0] dbg_pc, dbg_a, dbg_ir;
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

    // ---- 缓冲 ----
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

    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ---- 监视：把关键事件的时刻打印出来，和波形互相印证 ----
    always @(posedge clk) begin
        if (rx_valid)  $display("[%0t ns] rx_valid  拉高，rx_data = 0x%02h", $time, rx_data);
        if (in_valid && !$past_valid_dummy) ;
    end

    reg prev_in_valid = 1'b0, prev_in_ack = 1'b0, prev_out_valid = 1'b0;
    always @(posedge clk) begin
        if (in_valid && !prev_in_valid)  $display("[%0t ns] in_valid  拉高（in_buf 把字节挂住了）", $time);
        if (in_ack && !prev_in_ack)      $display("[%0t ns] in_ack    拉高（CPU 把字节取走了）", $time);
        if (in_valid && !prev_in_valid)  $display("[%0t ns]           in_data = 0x%02h '%c'", $time, in_data, in_data);
        if (~in_valid && prev_in_valid)  $display("[%0t ns] in_valid  落下", $time);
        if (tx_busy && !prev_tx_busy)    $display("[%0t ns] tx_busy   拉高（开始发一个字节，要 87us）", $time);
        if (!tx_busy && prev_tx_busy)    $display("[%0t ns] tx_busy   落下（发送完成）", $time);
        prev_in_valid  <= in_valid;
        prev_in_ack    <= in_ack;
        prev_tx_busy   <= tx_busy;
    end
    reg prev_tx_busy = 1'b0;

    // ---- TB 发一个字节 ----
    integer i;
    task send_byte(input [7:0] d);
        begin
            $display("[%0t ns] TB 开始发送 0x%02h '%c'", $time, d, d);
            rx_line = 1'b0;                              // 起始位
            repeat (CLKS_PER_BIT) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                rx_line = d[i];                          // 低位先
                repeat (CLKS_PER_BIT) @(posedge clk);
            end
            rx_line = 1'b1;                              // 停止位
            repeat (CLKS_PER_BIT) @(posedge clk);
            $display("[%0t ns] TB 发送完成", $time);
        end
    endtask

    // ---- 主流程 ----
    initial begin
        $dumpfile("buf_timing.vcd");
        $dumpvars(0, buf_timing_tb);        // 深度 0 = 把内部所有信号都录进去

        rst     = 1'b1;
        rx_line = 1'b1;

        repeat (20) @(posedge clk);
        $display("[%0t ns] 复位释放，CPU 应该停在 PC=0 的 IN 指令上等", $time);
        rst = 1'b0;

        repeat (20) @(posedge clk);
        send_byte(8'h41);                   // 'A'

        // 等三个 OUT 都发完（3 x 2340 拍）
        repeat (CLKS_PER_BIT * 12) @(posedge clk);

        $display("");
        $display("[%0t ns] 结束。halted = %0d, dbg_a = 0x%02h", $time, halted, dbg_a);
        $display("");
        $display("请在 GTKWave 里检查：");
        $display("  1. rx_valid 是不是只有 1 拍？");
        $display("  2. in_valid 是不是一直高到 in_ack？");
        $display("  3. dbg_pc 在 OUT 上是不是停了很久（tx_busy 期间）？");
        $finish;
    end

endmodule