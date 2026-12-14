; call_ret_test.asm —— 验证 CALL / RET 能正确返回
;   子程序把 A 设成 42，返回后检查 A == 42
;   通过: OUT 89 ('Y')       失败: OUT 78 ('N')

        CALL sub
        SUB k42
        JZ  pass
        LDI 78
        OUT
        HLT

pass:   LDI 89
        OUT
        HLT

sub:    LDI 42
        RET

        ORG 0x40
k42:    DB 42