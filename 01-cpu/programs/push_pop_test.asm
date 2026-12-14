; push_pop_test.asm —— PUSH / POP 保存恢复 A
;   通过: OUT 89 ('Y')

        LDI 42
        PUSH
        LDI 0
        POP
        SUB k42
        JZ  pass
        LDI 78
        OUT
        HLT

pass:   LDI 89
        OUT
        HLT

        ORG 0x40
k42:    DB 42