; 1 + 2 + ... + 10 = 55
; 内存布局：
;   mem[0x40] = 计数器 i
;   mem[0x41] = 累加和 sum
;   mem[0x42] = 常数 1
; 注意：v0.3 地址指令变 3 字节，代码涨到 0x2B，
;       所以数据必须从 0x40 起（原来 0x40 已被代码占用）。

        LDI 1          ; A = 1
        STA 0x42       ; mem[0x42] = 1
        LDI 0          ; A = 0
        STA 0x41       ; sum = 0
        LDI 10         ; A = 10
        STA 0x40       ; i = 10

loop:
        LDA 0x41       ; A = sum
        ADD 0x40       ; A = sum + i
        STA 0x41       ; sum = A
        LDA 0x40       ; A = i
        SUB 0x42       ; A = i - 1   （这一句会更新 Z 标志）
        STA 0x40       ; i = A
        JZ  done       ; 如果 i-1 == 0 → 跳出
        JMP loop

done:
        LDA 0x41       ; A = sum
        OUT            ; 输出 55
        HLT