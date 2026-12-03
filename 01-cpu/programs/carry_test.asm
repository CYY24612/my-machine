; carry_test.asm —— 验证 C 标志 + JC / JNC
;
; 覆盖 5 个点：
;   1) SUB 30-20 → C=0，JC  不该跳
;   2) SUB 10-20 → C=1，JC  该跳
;   3) C=1 时 JNC 不该跳
;   4) SUB 30-20 → C=0 时 JNC 该跳
;   5) ADD 255+1 → C=1（进位），JC 该跳
;
; 全部正确：OUT 输出 89（'Y'）
; 任何一步错：OUT 输出 78（'N'）

        ; ---- 1) C=0，JC 不跳 ----
        LDI 30
        SUB k20
        JC  fail

        ; ---- 2) C=1，JC 跳 ----
        LDI 10
        SUB k20
        JC  have_c1

fail:   LDI 78
        OUT
        HLT

have_c1:
        ; ---- 3) C=1，JNC 不跳 ----
        JNC fail

        ; ---- 4) C=0，JNC 跳 ----
        LDI 30
        SUB k20
        JNC have_c0
        JMP fail

have_c0:
        ; ---- 5) ADD 进位 ----
        LDI 255
        ADD one
        JC  add_ok
        JMP fail

add_ok:
        LDI 89
        OUT
        HLT

        ORG 0x40
k20:    DB 20
one:    DB 1