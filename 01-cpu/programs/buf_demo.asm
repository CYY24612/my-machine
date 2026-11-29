; buf_demo.asm —— 教学用：让 in_buf 和 out_ready 的时序都能在波形里看见
;
; 程序只有 5 条指令：IN; OUT; OUT; OUT; HLT
;
; 波形里要看的四件事：
;   1. 复位后 CPU 停在 PC=0 的 IN 上，一直等
;   2. TB 发完一个字节后，rx_valid 只有【1 拍】（37ns）
;   3. in_valid 拉高后【一直保持】，直到 CPU 给出 in_ack（也是 1 拍）
;   4. 三个连续的 OUT：第 2、3 个会被 out_ready 卡住约 87us（2340 拍）

        ORG 0
        IN
        OUT
        OUT
        OUT
        HLT