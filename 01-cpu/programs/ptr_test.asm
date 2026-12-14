; ptr_test.asm —— LDPI 装指针 + LDP 带自增逐字节遍历字符串
;   通过: OUT 依次为 H E L L O (72 69 76 76 79)，最后 A = 0

        LDPI msg
loop:   LDP
        JZ  done
        OUT
        JMP loop
done:   HLT

        ORG 0x40
msg:    DB 72, 69, 76, 76, 79, 0        ; "HELLO"