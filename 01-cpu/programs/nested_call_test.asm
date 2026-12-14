; nested_call_test.asm —— 两层 CALL，验证栈没把返回地址搞乱
;   外层 → 内层 → 返回外层 → 返回主程序
;   通过: OUT 89 ('Y')

        CALL outer
        SUB k89
        JZ  pass
        LDI 78
        OUT
        HLT

pass:   LDI 89
        OUT
        HLT

outer:  CALL inner
        RET

inner:  LDI 89
        RET

        ORG 0x40
k89:    DB 89