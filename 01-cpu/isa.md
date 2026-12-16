# 我的 CPU · 指令集（v0.3）

> 变更记录：
> - v0.1：10 条指令
> - v0.2：加 INC/DEC/LDX/STX/IN/JMPX、C 标志 + JC/JNC（18 条）
> - **v0.3：16 位地址（16 KB 内存）、27 条指令、栈（CALL/RET/PUSH/POP）、指针寄存器 P**
> - 参考模型 `cpu_ref.py` 与 RTL `rtl/cpu.v` 语义一致；`run.sh` 16/16（2026-12-16）

## 机器模型

| 项 | 值 |
| --- | --- |
| 数据宽度 | **8 位**（A、ALU） |
| 地址宽度 | **16 位**（PC、地址操作数、P） |
| 实际内存 | **16 KB**：`0x0000 ~ 0x3FFF` |
| 越界访问 | 读回 0、写忽略（模型约定，不触发异常） |
| 寄存器 | `A`(8) `PC`(16) `SP`(8) `P`(16) `Z` `C` |
| 栈区 | `0x3F00 ~ 0x3FFF`（256 字节，向低地址增长） |
| 复位后 | `PC=0 SP=0xFF P=0 A=0 Z=0 C=0` |
| 拍数 | 2 / 3 / 4（见下表）；`OUT`/`IN` 另加等待 |
| 未知操作码 | **1 字节 NOP**（2 拍） |

## 操作数格式（v0.3 的核心变化）

```
① 无操作数：  opcode                       1 字节
② 立即数：    opcode | imm8                2 字节
③ 16 位操作数：opcode | lo | hi            3 字节（小端；地址或立即数都这样）
```

---

## ⚠️ 必须记住的四个坑

### 坑 1：**除 LDI/ADDI/SUBI 外，操作数都是「地址」**

```asm
        LDI 30
        SUB 20          ; ❌ 不是「减 20」，是「减 mem[0x0014]」
        SUB k20         ; ✅ 减 mem[k20]
...
k20:    DB 20
```

**只有 `LDI` / `ADDI` / `SUBI` 接受立即数**。其余（LDA/STA/ADD/SUB/JMP/JZ/JC/JNC/LDX/STX/JMPX/CALL/SETP）都是地址。

### 坑 2：`INC` / `DEC` **不更新 C**

只更新 Z。要用进位判断请用 `ADD`/`SUB`/`ADDI`/`SUBI`。

### 坑 3：`LDX` / `STX` / `JMPX` 的指针**仍是 8 位**（见 §"间接寻址"）

它们只能访问低 256 字节（`0x0000~0x00FF`）；访问 16 KB 请用 **P 寄存器**（`LDPI/SETP/LDP/STP`）。

### 坑 4：未知操作码 = 1 字节 NOP

不在表里的编码一律当 NOP（**占 1 字节、2 拍**）。以前（v0.2 早期）会被当成"带操作数"吃掉下一条指令——`0xFF` 那个坑就是这么来的。

---

## 指令表（27 条）

| 助记符 | 编码 | 操作数 | 字节 | 拍 | 动作 |
| --- | --- | --- | ---: | ---: | --- |
| NOP | 0x00 | — | 1 | 2 | 什么都不做 |
| LDA a | 0x01 | addr16 | 3 | 4 | `A = mem[a]`；Z 更新 |
| STA a | 0x02 | addr16 | 3 | 4 | `mem[a] = A` |
| ADD a | 0x03 | addr16 | 3 | 4 | `A += mem[a]`；Z、C 更新 |
| SUB a | 0x04 | addr16 | 3 | 4 | `A -= mem[a]`；Z、C 更新 |
| LDI v | 0x05 | imm8 | 2 | 3 | `A = v`；Z 更新 |
| JMP a | 0x06 | addr16 | 3 | 4 | `PC = a` |
| JZ a | 0x07 | addr16 | 3 | 4 | `if Z: PC = a` |
| OUT | 0x08 | — | 1 | 2+等 | 输出 A，`out_valid` 一拍 |
| INC | 0x09 | — | 1 | 2 | `A++`；Z 更新（**不动 C**） |
| DEC | 0x0A | — | 1 | 2 | `A--`；Z 更新（**不动 C**） |
| LDX a | 0x0B | addr16 | 3 | 5 | `A = mem[mem[a]]`（**8 位指针**） |
| STX a | 0x0C | addr16 | 3 | 5 | `mem[mem[a]] = A`（**8 位指针**） |
| IN | 0x0D | — | 1 | 2+等 | `A = in_data`，发 `in_ack` |
| JMPX a | 0x0E | addr16 | 3 | 5 | `PC = mem[a]`（**8 位目标**） |
| HLT | 0x0F | — | 1 | 2 | 停机 |
| JC a | 0x10 | addr16 | 3 | 4 | `if C: PC = a` |
| JNC a | 0x11 | addr16 | 3 | 4 | `if !C: PC = a` |
| ADDI v | 0x12 | imm8 | 2 | 3 | `A += v`；Z、C 更新 |
| SUBI v | 0x13 | imm8 | 2 | 3 | `A -= v`；Z、C 更新（借位） |
| **CALL a** | 0x14 | addr16 | 3 | **6** | 压返回地址（2 字节），`PC = a` |
| **RET** | 0x15 | — | 1 | **3** | 弹出 2 字节 → PC |
| **PUSH** | 0x16 | — | 1 | **2** | `mem[0x3F00+SP] = A; SP--` |
| **POP** | 0x17 | — | 1 | **2** | `SP++; A = mem[0x3F00+SP]`；Z 更新 |
| **SETP a** | 0x18 | addr16 | 3 | **5** | `P = mem16[a]`（从内存装指针，小端） |
| **LDP** | 0x19 | — | 1 | **2** | `A = mem[P]`；`P++`；Z 更新 |
| **STP** | 0x1A | — | 1 | **2** | `mem[P] = A`；`P++` |
| **LDPI v16** | 0x1B | imm16 | 3 | 4 | `P = v16` |

> `CALL` 的 6 拍 = FETCH + OP1 + OP2 + 压 hi + 压 lo + 跳。
> RTL 的 `tb/cpu_tb.v` 计数比模型多 1 拍（停机检测那一拍），这是测试台的计数方式，不是 CPU 多一拍。

---

## C 标志

| 指令 | C = |
| --- | --- |
| ADD / ADDI | 进位：`(A + 操作数) > 0xFF` |
| SUB / SUBI | 借位：`原 A < 操作数` |
| 其他 | 保持不变 |

`SUB`/`SUBI` 判断借位用的是**修改前的 A**。

### 用 SUB + JC/JNC 做比较

| 想判断 | 写法 |
| --- | --- |
| `A == B` | `SUB B; JZ 相等` |
| `A != B` | `SUB B; JZ 跳过; JMP 不等` |
| `A < B` | `SUB B; JC 小于` |
| `A >= B` | `SUB B; JNC 大于等于` |
| `A > B` | `SUB B; JC 不大于; JZ 不大于; JMP 大于` |
| `A <= B` | `SUB B; JC 小于等于; JZ 小于等于` |

---

## 栈与函数调用（v0.3 新增）

| 项 | 值 |
| --- | --- |
| 栈区 | `0x3F00 ~ 0x3FFF` |
| `SP` 初值 | `0xFF`（栈顶） |
| 增长方向 | 向**低地址** |
| `PUSH` | 先写 `mem[0x3F00+SP]`，再 `SP--` |
| `POP` | 先 `SP++`，再读 `mem[0x3F00+SP]` |
| `CALL` | 先压返回地址**高字节**，再压**低字节**，然后 `PC = a` |
| `RET` | 先弹**低字节**，再弹**高字节**，拼成 PC |
| 栈溢出/下溢 | **不检测**（SP 8 位回绕） |

```asm
; call_ret_test 的写法
        CALL sub
        ...          ; 回到这里
sub:    LDI 42
        RET
```

> **返回地址是 `CALL` 的下一条指令**（CALL 的 3 个字节已经过了）。
> `PUSH`/`POP` 只操作 A；要保存别的值请 `LDA` 后再 PUSH。

---

## 指针寄存器 P（v0.3 新增）

`P` 是独立的 16 位寄存器（不是内存里的变量），用来访问整个 16 KB：

| 指令 | 动作 |
| --- | --- |
| `LDPI v16` | `P = v16`（立即数，如 `LDPI 0x0200`） |
| `SETP a` | `P = mem[a] \| mem[a+1] << 8`（从内存里读 2 字节） |
| `LDP` | `A = mem[P]`；`P++`；Z 更新 |
| `STP` | `mem[P] = A`；`P++` |

**典型用途**：遍历字符串/数组（`*p++`）：

```asm
        LDPI msg
loop:   LDP              ; A = mem[P]，P++
        JZ  done
        OUT
        JMP loop
done:   HLT
```

---

## 间接寻址（LDX / STX / JMPX）——**指针仍是 8 位**

`LDX a` 里的 `a` 是 16 位地址；它指向的内存字节才是**指针（8 位）**：

```asm
ptr:    DB 0x30          ; ptr 里存着 0x30
...
        LDX ptr          ; 读 mem[ptr]=0x30 → 再读 mem[0x30]
```

| 指令 | 语义 |
| --- | --- |
| `LDX a` | `A = mem[ mem[a] ]`，Z 更新 |
| `STX a` | `mem[ mem[a] ] = A` |
| `JMPX a` | `PC = mem[a]`（目标 0..255） |

**只能访问低 256 字节**。要访问 0x00FF 以上，用 P 寄存器（`LDPI/SETP/LDP/STP`）。

---

## 状态机（RTL：7 个状态，3 位）

```
S_FETCH : ir = mem[pc]; pc++                          → is_operand 分派
S_OP1   : tmp[7:0] = mem[pc]; pc++                    → is_addr16||is_imm16 ? S_OP2 : S_EXEC
S_OP2   : tmp[15:8] = mem[pc]; pc++                   → S_EXEC
S_EXEC  : 执行（单字节/立即数/地址类主拍）               → 见下
S_EXEC2 : 第二拍（LDX/STX/JMPX 用 ptr；SETP；CALL 压 lo；RET 弹）→ 见下
S_EXEC3 : 第三拍（CALL：pc <= tmp）                     → S_FETCH
S_STOP  : halted 后停住
```

| 指令类型 | 状态序列 | 拍 |
| --- | --- | ---: |
| 单字节 | FETCH → EXEC | 2 |
| 立即数（LDI/ADDI/SUBI） | FETCH → OP1 → EXEC | 3 |
| 地址（LDA/STA/ADD/SUB/JMP/JZ/JC/JNC） | FETCH → OP1 → OP2 → EXEC | 4 |
| LDX/STX/JMPX | FETCH → OP1 → OP2 → EXEC(读指针字节) → EXEC2(用 ptr) | 5 |
| SETP | FETCH → OP1 → OP2 → EXEC(读 lo) → EXEC2(读 hi 并设 P) | 5 |
| LDPI | FETCH → OP1 → OP2 → EXEC | 4 |
| CALL | FETCH → OP1 → OP2 → EXEC(压 hi) → EXEC2(压 lo) → EXEC3(跳) | 6 |
| RET | FETCH → EXEC(sp++ 读 lo) → EXEC2(sp++ 读 hi 并设 pc) | 3 |
| PUSH/POP/LDP/STP | FETCH → EXEC | 2 |

### ⚠️ 加新指令要同步的地方

| 位置 | 改什么 |
| --- | --- |
| `rtl/cpu.v` 的 `is_operand` / `is_addr16` / `is_imm16` | 操作数分类 |
| `S_FETCH` / `S_OP1` 的分派 | 自动跟随上面三个函数 |
| `S_EXEC` / `S_EXEC2` / `S_EXEC3` | 执行分支 |
| `cpu_ref.py` | 匹配的操作数表 + 语义 + 拍数 |
| `01-cpu/tools/asm.py` | 操作数类别表（`ADDR16`/`IMM8`/`IMM16`） |
| `isa.md`（本文档） | 指令表 |

**漏了 `is_operand`** → 新指令被当无操作数 → 吞错字节；**漏了 `asm.py`** → 汇编器生成错误字节。

---

## 已知限制

| 限制 | 说明 |
| --- | --- |
| 无 `JNZ` | `A != B` 要 `JZ 跳过; JMP 不等` |
| `LDX/STX/JMPX` 只有 8 位指针 | 大范围访问用 P 寄存器 |
| 无栈溢出检测 | SP 8 位回绕 |
| 无中断 / 无异常 | `IN` 死等，`OUT` 等 `out_ready` |
| 无缓存/流水线 | 27 MHz 用不上 |
| 无硬件乘除 | 软件实现 |