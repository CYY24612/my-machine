# 我的 CPU · 指令集（v0.2）

> 变更记录：v0.1（10 条）→ 加 INC/DEC/LDX/STX/IN/JMPX（16 条）→ **v0.2 加 C 标志 + JC/JNC（18 条）**

## 机器模型

- 8 位数据、8 位地址（256 字节内存）
- 一个累加器 **A**、零标志 **Z**、进位/借位标志 **C**
- 多周期：单字节指令 2 拍，带操作数指令 3 拍（`IN` 另加等待）
- 复位后：`A=0 Z=0 C=0 PC=0`

---

## ⚠️ 三个必须记住的坑

### 坑 1：**算术指令的操作数是「地址」，不是立即数**

```asm
        LDI 30
        SUB 20          ; ❌ 不是「减 20」，是「减 mem[0x14]」
        SUB k20         ; ✅ 正确：减 mem[k20]
...
k20:    DB 20
```

**所有带 addr 操作数的指令都是内存访问**（LDA/STA/ADD/SUB/LDX/STX/JMP/JZ/JMPX/JC/JNC）。
**只有 `LDI` 接受立即数。**

### 坑 2：`INC` / `DEC` **不更新 C**

它们只更新 Z。想用进位判断就用 `ADD`/`SUB`：

```asm
        LDI 255
        ADD one         ; A = 0，C = 1（进位）
        INC             ; A = 1，C 保持上一条的值 —— 别指望 INC 设 C
```

### 坑 3：**未知操作码 = 1 字节 NOP**

不在下表里的编码，一律当作 `NOP`（**占 1 字节、2 拍**）。
这条行为是 2026-11-28 才修的——之前未知操作码会被当成"带操作数"，**吃掉下一条指令**。

---

## 指令表

| 助记符 | 编码 | 操作数 | 动作 | 拍数 |
| --- | --- | --- | --- | --- |
| NOP | 0x00 | — | 什么都不做 | 2 |
| LDA a | 0x01 | addr | `A = mem[addr]`；Z 更新 | 3 |
| STA a | 0x02 | addr | `mem[addr] = A` | 3 |
| ADD a | 0x03 | addr | `A = A + mem[addr]`；**Z、C 更新** | 3 |
| SUB a | 0x04 | addr | `A = A - mem[addr]`；**Z、C 更新** | 3 |
| LDI v | 0x05 | **imm** | `A = v`；Z 更新 | 3 |
| JMP a | 0x06 | addr | `PC = addr` | 3 |
| JZ a | 0x07 | addr | `if Z: PC = addr` | 3 |
| OUT | 0x08 | — | 输出 A，`out_valid` 拉高一拍（等 `out_ready`） | 2 + 等待 |
| INC | 0x09 | — | `A = A + 1`；Z 更新（**不动 C**） | 2 |
| DEC | 0x0A | — | `A = A - 1`；Z 更新（**不动 C**） | 2 |
| LDX a | 0x0B | addr | **间接读** `A = mem[mem[addr]]`；Z 更新 | 3 |
| STX a | 0x0C | addr | **间接写** `mem[mem[addr]] = A` | 3 |
| IN | 0x0D | — | `A = in_data`（等 `in_valid`），发 `in_ack` | 2 + 等待 |
| JMPX a | 0x0E | addr | **间接跳** `PC = mem[addr]` | 3 |
| HLT | 0x0F | — | 停机 | 2 |
| **JC a** | **0x10** | addr | `if C: PC = addr` | **3** |
| **JNC a** | **0x11** | addr | `if !C: PC = addr` | **3** |

---

## C 标志的语义

| 指令 | C 变成什么 |
| --- | --- |
| **ADD** | **进位**：`C = (A + operand) > 0xFF` |
| **SUB** | **借位**：`C = (原 A) < operand` |
| 其他 | **保持不变** |

**RTL 实现**（关键行）：

```verilog
OP_ADD: c <= (({1'b0, a} + {1'b0, mem[tmp]}) > 9'h0FF);   // 9 位相加才看得见进位
OP_SUB: c <= (a < mem[tmp]);                              // 用「原 A」比较
```

> **注意 SUB 用的是修改前的 A**（`a` 在非阻塞赋值里还是旧值）——这正是我们想要的。

---

## 用 SUB + JC/JNC 做「比较」

CPU 没有 `CMP`，但 `SUB` + `JC/JNC` 等价于比较（**会破坏 A**，需要先保存）：

| 想判断 | 写法 |
| --- | --- |
| `A == B` | `SUB B; JZ 相等` |
| `A != B` | `SUB B; JZ 跳过; JMP 不等` |
| `A < B` | `SUB B; JC 小于` |
| `A >= B` | `SUB B; JNC 大于等于` |
| `A > B` | `SUB B; JC 不大于; JZ 不大于; JMP 大于`（两级筛） |
| `A <= B` | `SUB B; JC 小于等于; JZ 小于等于` |

**典型用法**（条件分支）：

```asm
        LDA val
        SUB k_threshold
        JNC below_ok        ; A >= threshold → 跳到安全分支
        LDI 89              ; 'Y'
        OUT
        HLT
below_ok:
        LDI 78              ; 'N'
        OUT
        HLT
```

---

## 状态机（RTL 用）

```
S_FETCH:  ir = mem[pc]; pc = pc+1                    → S_EXEC
S_EXEC:   按 ir 分派
            · 单字节指令（NOP/OUT/HLT/INC/DEC/IN）：执行 → S_FETCH
            · 带操作数指令（白名单 12 条）：tmp = mem[pc]; pc = pc+1 → S_EXEC2
            · 未知操作码：当 NOP → S_FETCH
S_EXEC2:  用 tmp 执行 → S_FETCH
S_STOP:   halted 后停在这里
```

### ⚠️ 加新指令要同步**三处**

| # | 位置 | 内容 |
| --- | --- | --- |
| 1 | `S_EXEC` 的 `case (ir)` | 单字节指令的处理 |
| 2 | `S_EXEC` 里 `default` 内的**操作数白名单** | 哪些编码要取操作数 |
| 3 | `S_EXEC2` 的 `case (ir)` | 用 tmp 执行 |

**漏了第 2 处** → 新指令会"吃掉下一条指令"（`0xFF` 那个坑就是这么来的）。
**改完必须**：`cpu_ref.py` 同步 + `run.sh` 加测试。

---

## 间接寻址（LDX / STX）

`LDX ptr` 里的 `ptr` 是**一个地址**，该地址里存的是**目标地址**：

```asm
ptr:    DB 0x30          ; ptr 里存着 0x30
...
        LDX ptr          ; 先读 mem[ptr] = 0x30，再读 mem[0x30]
```

**不是 6502 的 X 寄存器**，是"用变量当地址"（指针）。

**典型用途**：数组遍历

```asm
        LDI arr          ; A = 数组首地址
        STA ptr
loop:
        LDX ptr          ; A = 当前元素
        ...
        LDA ptr
        INC
        STA ptr
```

> ⚠️ **综合注意**：`mem[mem[tmp]]` 是嵌套索引，仿真没问题，但部分综合器不喜欢。
> 若 Gowin 报错，改成先读地址到 `tmp2` 再访存（多一拍），语义不变。

---

## 示例程序（3 + 5）

```
地址  编码   助记符      说明
00    05     LDI 3      A = 3
01    03
02    02     STA 0x10   mem[0x10] = 3
03    10
04    05     LDI 5      A = 5
05    05
06    03     ADD 0x10   A = 5 + 3 = 8
07    10
08    08     OUT        输出 8
09    0F     HLT        停机
```

期望：**OUT 输出 8，停机时 A = 8**。

---

## 已知限制

| 限制 | 说明 |
| --- | --- |
| 没有立即数运算 | `ADDI` / `SUBI` 不存在，常量必须先 `DB` 到内存 |
| 没有 `JNZ` | `A != B` 要 `JZ 跳过; JMP 不等` 两条 |
| 没有栈 / `CALL` / `RET` | ⑥ BASIC 的前置障碍 |
| 内存 256 字节 | ⑥ 需要先扩地址（或分页） |