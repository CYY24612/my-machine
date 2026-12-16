// cpu.v —— 8 位多周期 CPU（v0.1）
//
// 内存布局：256 x 8，程序从 0x00 开始，数据区建议 0x10 起
// 指令：见 isa.md
// 每个带操作数的指令占 3 拍（取指 / 取操作数 / 执行），单字节指令占 2 拍
//
// 这是"能看懂"优先的写法：一个 always 块，一个 case，状态机只有 4 个状态。

`timescale 1ns / 1ps

module cpu (
    input  wire       clk,
    input  wire       rst,
    input  wire       out_ready,  // OUT 握手：1 = 外设空闲，可接收
    input  wire [7:0] in_data,
    input  wire       in_valid,
    // 对外输出
    output reg  [7:0] out_data,   // OUT 指令的数据
    output reg        out_valid,  // OUT 时拉高一拍
    output reg        in_ack,
    output reg        halted,     // HLT 后为 1
    // 调试观察
    output wire [15:0] dbg_pc,
    output wire [7:0] dbg_a,
    output wire [7:0] dbg_ir,
    output wire       dbg_z
);

    // ---- 指令编码 ----
    localparam OP_NOP = 8'h00, OP_LDA = 8'h01, OP_STA = 8'h02, OP_ADD = 8'h03,
               OP_SUB = 8'h04, OP_LDI = 8'h05, OP_JMP = 8'h06, OP_JZ  = 8'h07,
               OP_OUT = 8'h08, OP_HLT = 8'h0F,
               OP_INC = 8'h09, OP_DEC = 8'h0A, OP_LDX = 8'h0B, OP_STX = 8'h0C,
               OP_IN = 8'h0D, OP_JMPX = 8'h0E,
               OP_JC = 8'h10, OP_JNC = 8'h11,
               OP_ADDI = 8'h12, OP_SUBI = 8'h13,
               OP_CALL = 8'h14, OP_RET = 8'h15, OP_PUSH = 8'h16, OP_POP = 8'h17,
               OP_SETP = 8'h18, OP_LDP = 8'h19, OP_STP = 8'h1A, OP_LDPI = 8'h1B;

    // ---- 状态 ----
    localparam S_FETCH = 3'd0, S_OP1 = 3'd1, S_OP2 = 3'd2, S_EXEC = 3'd3, S_EXEC2 = 3'd4, S_EXEC3 = 3'd5, S_STOP = 3'd6;
    localparam [15:0] STACK_BASE = 16'h3F00;

    reg [7:0] sp;
    reg [15:0] p;

    reg [7:0] mem [0:16383];
    reg [15:0] pc, tmp, ptr;
    reg [7:0] a, ir;
    reg       z;
    reg       c;
    reg [2:0] state;

    assign dbg_pc = pc;
    assign dbg_a  = a;
    assign dbg_ir = ir;
    assign dbg_z  = z;

    function is_operand;
        input [7:0] op;
        begin
            case (op)
                OP_LDA, OP_STA, OP_ADD, OP_SUB, OP_JMP, OP_JZ,
                OP_JC, OP_JNC, OP_LDX, OP_STX, OP_JMPX,
                OP_LDI, OP_ADDI, OP_SUBI,
                OP_CALL, OP_SETP, OP_LDPI: is_operand = 1'b1;
                default:                   is_operand = 1'b0;
            endcase
        end
    endfunction

    function is_addr16;
        input [7:0] op;
        begin
            case (op)
                OP_LDA, OP_STA, OP_ADD, OP_SUB, OP_JMP, OP_JZ,
                OP_JC, OP_JNC, OP_LDX, OP_STX, OP_JMPX,
                OP_CALL, OP_SETP: is_addr16 = 1'b1;
                default:                                is_addr16 = 1'b0;
            endcase
        end
    endfunction

    function is_imm16;
        input [7:0] op;
        begin
            case (op)
                OP_LDPI: is_imm16 = 1'b1;
                default:                                is_imm16 = 1'b0;
            endcase
        end
    endfunction

    // ---- 程序装载 ----
    integer i;
    initial begin
        for (i = 0; i < 16384; i = i + 1)
            mem[i] = 8'h00;
        $readmemh("programs/prog.hex", mem);  // 由 run.sh 把要跑的程序拷成 prog.hex
    end

    // ---- 主状态机 ----
    always @(posedge clk) begin
        if (rst) begin
            pc        <= 16'h0000;
            a         <= 8'h00;
            ir        <= 8'h00;
            tmp       <= 16'h0000;
            ptr       <= 16'h0000;
            sp        <= 8'hFF;
            p         <= 16'h0000;
            z         <= 1'b0;
            c         <= 1'b0;
            state     <= S_FETCH;
            halted    <= 1'b0;
            out_valid <= 1'b0;
            in_ack    <= 1'b0;
            out_data  <= 8'h00;
        end else if (!halted) begin
            case (state)
                // 第 1 拍：取指令
                S_FETCH: begin
                    ir        <= mem[pc];
                    pc        <= pc + 16'd1;
                    out_valid <= 1'b0;          // OUT 只亮一拍
                    in_ack    <= 1'b0;
                    state     <= is_operand(mem[pc]) ? S_OP1 : S_EXEC;
                end

                S_OP1: begin
                    tmp[7:0] <= mem[pc];
                    pc       <= pc + 16'd1;
                    state    <= (is_addr16(ir) || is_imm16(ir)) ? S_OP2 : S_EXEC;
                end
            
                S_OP2: begin
                    tmp[15:8] <= mem[pc];
                    pc       <= pc + 16'd1;
                    state    <= S_EXEC;
                end

                // 第 2 拍：单字节指令直接执行；带操作数的先取操作数
                S_EXEC: begin
                    case (ir)
                        OP_NOP:  state <= S_FETCH;
                        OP_OUT:  if (out_ready) begin   // 外设忙就停在这拍等
                                     out_data  <= a;
                                     out_valid <= 1'b1;
                                     state     <= S_FETCH;
                                 end
                        OP_HLT:  begin
                                     halted <= 1'b1;
                                     state  <= S_STOP;
                                 end
                        OP_INC:  begin
                                     a <= a + 8'd1;
                                     z <= ((a + 8'd1) == 8'h00);
                                     state <= S_FETCH;
                                 end
                        OP_DEC:  begin
                                     a <= a - 8'd1;
                                     z <= ((a - 8'd1) == 8'h00);
                                     state <= S_FETCH;
                                 end
                        OP_IN:  if (in_valid) begin
                                     a <= in_data;
                                     z <= (in_data == 8'h00);
                                     in_ack <= 1'b1;
                                     state <= S_FETCH;
                                 end
                        OP_LDI: begin
                                    a <= tmp[7:0];
                                    z <= (tmp[7:0] == 8'h00);
                                    state <= S_FETCH;
                                end
                        OP_ADDI: begin
                                    a <= a + tmp[7:0];
                                    z <= ((a + tmp[7:0]) == 8'h00);
                                    c <= (({1'b0, a} + {1'b0, tmp[7:0]}) > 9'h0FF);
                                    state <= S_FETCH;
                                end
                        OP_SUBI: begin
                                    c <= (a < tmp[7:0]);
                                    a <= a - tmp[7:0];
                                    z <= ((a - tmp[7:0]) == 8'h00);
                                    state <= S_FETCH;
                                end

                        OP_LDA  : begin a <= mem[tmp]; z <= (mem[tmp] == 8'h00); state <= S_FETCH; end
                        OP_STA  : begin mem[tmp] <= a; state <= S_FETCH; end
                        OP_ADD  : begin 
                                    a <= a + mem[tmp]; 
                                    z <= ((a + mem[tmp]) == 8'h00);
                                    c <= (({1'b0, a} + {1'b0, mem[tmp]}) > 9'h0FF);
                                    state <= S_FETCH;
                                  end
                        OP_SUB  : begin 
                                    a <= a - mem[tmp]; 
                                    z <= ((a - mem[tmp]) == 8'h00);
                                    c <= (a < mem[tmp]);
                                    state <= S_FETCH; 
                                  end

                        OP_JMP  : begin pc <= tmp; state <= S_FETCH; end
                        OP_JZ   : begin if (z) pc <= tmp; state <= S_FETCH; end
                        OP_JC   : begin if (c) pc <= tmp; state <= S_FETCH; end
                        OP_JNC  : begin if (!c) pc <= tmp; state <= S_FETCH; end

                        OP_LDX, OP_STX, OP_JMPX: begin
                                    ptr[7:0] <= mem[tmp];
                                    state <= S_EXEC2;
                                end
                        OP_LDPI : begin p <= tmp; state <= S_FETCH; end
                        OP_LDP  : begin a <= mem[p]; z <= (mem[p] == 8'h00); p <= p + 16'd1; state <= S_FETCH; end
                        OP_STP  : begin mem[p] <= a; p <= p + 16'd1; state <= S_FETCH; end
                        OP_PUSH : begin mem[STACK_BASE + sp] <= a; sp <= sp - 8'd1; state <= S_FETCH; end
                        OP_POP  : begin
                                    sp <= sp + 8'd1;
                                    a <= mem[STACK_BASE + sp + 16'd1];
                                    z <= (mem[STACK_BASE + sp + 16'd1] == 8'h00);
                                    state <= S_FETCH;
                                  end
                        OP_SETP : begin ptr[7:0] <= mem[tmp]; state <= S_EXEC2; end
                        OP_CALL : begin 
                                    mem[STACK_BASE + sp] <= pc[15:8];
                                    sp <= sp - 8'd1;
                                    state <= S_EXEC2;
                                  end
                        OP_RET  : begin
                                    sp <= sp + 8'd1;
                                    ptr[7:0] <= mem[STACK_BASE + sp + 16'd1];
                                    state <= S_EXEC2;
                                  end
                        default: state <= S_FETCH;
                    endcase
                end

                // 第 3 拍：用 tmp（操作数）执行
                S_EXEC2: begin
                    case (ir)
                        OP_LDX: begin                       // 间接读：A = mem[mem[tmp]]
                                    a <= mem[ptr[7:0]];
                                    z <= (mem[ptr[7:0]] == 8'h00);
                                    state <= S_FETCH;
                                end
                        OP_STX: begin mem[ptr[7:0]] <= a; state <= S_FETCH; end
                        OP_JMPX: begin pc <= {8'h00, ptr[7:0]}; state <= S_FETCH; end
                        OP_SETP: begin p <= {mem[tmp + 16'd1], ptr[7:0]}; state <= S_FETCH; end
                        OP_CALL: begin 
                                    mem[STACK_BASE + sp] <= pc[7:0];
                                    sp <= sp - 8'd1;
                                    state <= S_EXEC3;
                                 end
                        OP_RET : begin
                                    sp <= sp + 8'd1;
                                    pc <= {mem[STACK_BASE + sp + 16'd1], ptr[7:0]};
                                    state <= S_FETCH;
                                 end
                        default: state <= S_FETCH;
                    endcase
                end
                
                S_EXEC3: begin
                    case (ir)
                        OP_CALL: pc <= tmp;
                        default: ;
                    endcase
                    state <= S_FETCH;
                end

                S_STOP: state <= S_STOP;
            endcase
        end
    end

endmodule