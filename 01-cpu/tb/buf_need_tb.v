// buf_need_tb.v —— A/B 对比：证明 in_buf 不是可选的
//
// 程序（programs/buf_need.hex）：IN; OUT; OUT; JMP 0
//
// TB 连发两个字节 'A' 和 'B'。两个 OUT 共 173us，这期间 CPU 不在 IN 上，
// 而 uart_rx 收到的第二个字节只会闪一下 37ns。
//
// 两种编译方式：
//   有 in_buf :  iverilog -o good.vvp ... tb/buf_need_tb.v
//   没有 in_buf: iverilog -DNO_IN_BUF -o bad.vvp ... tb/buf_need_tb.v
//
// 观察：rx_ok_count 都是 2（两个字节都从线上收完了），
//       但 ack_count 一个是 2、一个是 1 —— 差的那一个就是被丢掉的。
`timescale 1ns / 1ps

module buf_need_tb;

    localparam integer CLKS_PER_BIT = 234;
    localparam real    CLK_PERIOD   = 37.037;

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

    // ---- 关键：两种接法 ----
`ifdef NO_IN_BUF
    // 直接把 uart_rx 的单拍脉冲接到 CPU
    assign in_data  = rx_data;
    assign in_valid = rx_valid;
`else
    in_buf u_buf (
        .clk(clk), .rst(rst),
        .src_data(rx_data), .src_valid(rx_valid),
        .out_data(in_data), .out_valid(in_valid), .out_ack(in_ack)
    );
`endif

    // ---- 发送器 ----
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(rst),
        .tx_start(out_valid), .tx_data(out_data),
        .tx(tx_line), .tx_busy(tx_busy)
    );

    // ---- 时钟 ----
    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ---- 计数 ----
    integer rx_ok_count = 0;        // uart_rx 收完了几个字节
    integer ack_count   = 0;        // CPU 实际取走了几个字节
    integer out_count   = 0;        // CPU 发出了几个字节

    always @(posedge clk) begin
        if (rx_valid) rx_ok_count <= rx_ok_count + 1;
        if (in_ack)   ack_count   <= ack_count + 1;
        if (out_valid) out_count  <= out_count + 1;
    end

    // ---- 发一个字节 ----
    integer i;
    task send_byte(input [7:0] d);
        begin
            $display("[%0t] TB 发送 0x%02h '%c'", $time, d, d);
            rx_line = 1'b0;
            repeat (CLKS_PER_BIT) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                rx_line = d[i];
                repeat (CLKS_PER_BIT) @(posedge clk);
            end
            rx_line = 1'b1;
            repeat (CLKS_PER_BIT) @(posedge clk);
        end
    endtask

    // ---- 主流程 ----
    initial begin
        $timeformat(-9, 1, " ns", 12);
`ifdef NO_IN_BUF
        $dumpfile("buf_need_bad.vcd");
`else
        $dumpfile("buf_need_good.vcd");
`endif
        $dumpvars(0, buf_need_tb);

        rst     = 1'b1;
        rx_line = 1'b1;

        repeat (20) @(posedge clk);
        rst = 1'b0;
        repeat (10) @(posedge clk);

`ifdef NO_IN_BUF
        $display("");
        $display("=========== 这组【没有】 in_buf ===========");
`else
        $display("");
        $display("=========== 这组【有】 in_buf ===========");
`endif

        // 连发两个字节：'A' 立刻发，'B' 紧跟着发
        send_byte(8'h41);
        send_byte(8'h42);

        // 等 CPU 处理完（两个 OUT 加余量）
        repeat (CLKS_PER_BIT * 40) @(posedge clk);

        $display("");
        $display("---------------- 结果 ----------------");
        $display("  串口线上收完的字节数 rx_ok_count = %0d", rx_ok_count);
        $display("  CPU 实际取走的字节数 ack_count   = %0d", ack_count);
        $display("  CPU 发出的字节数     out_count   = %0d", out_count);
        $display("  CPU 当前的 A         dbg_a       = 0x%02h", dbg_a);
        $display("--------------------------------------");
        $display("");
        if (ack_count >= 2)
            $display("  第二个字节被保住了（它在 OUT 期间到达，被 in_buf 挂住）");
        else
            $display("  第二个字节丢了（它在 OUT 期间到达，37ns 的脉冲没人接）");
        $finish;
    end

endmodule