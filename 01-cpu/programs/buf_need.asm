; buf_need.asm —— A/B 对比实验：证明 in_buf 是必须的
;
; 程序：IN; OUT; OUT; JMP 0
;
; 两个连续的 OUT 要 173us，这期间 CPU 完全不在 IN 上。
; 如果此时串口又送来一个字节：
;   有 in_buf -> 字节被挂住，CPU 回到 IN 时取走
;   没 in_buf -> rx_valid 的 37ns 脉冲打在 OUT 期间，永久丢失

        ORG 0
        IN
        OUT
        OUT
        JMP 0