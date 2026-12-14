"""8 位 CPU 的汇编器（两遍扫描）——**ISA v0.3**（16 位地址）

用法：
    python asm.py programs/add.asm -o programs/add.hex -l programs/add.lst

三种操作数格式（v0.3 的核心变化）：
    ① 无操作数   opcode                     1 字节
    ② 立即数     opcode | imm8              2 字节
    ③ 地址       opcode | addr_lo | addr_hi 3 字节（小端）

支持语法：
    ; 注释
    label:                定义标号（当前地址，16 位）
    ORG 0x0040            把下一条指令/数据放到指定地址（0x0000~0x3FFF）
    DB 1, 2, 0xFF         直接放字节（初始化数据用）
    NOP / OUT / HLT       无操作数
    LDA addr / JMP addr   地址类（2 字节操作数）
    LDI imm / ADDI imm    立即数（1 字节）
    LDPI imm16            16 位立即数（2 字节）

hex 输出：每行一个字节；地址跳变时输出 @xxxx（4 位，$readmemh 认识）。
"""

import re
import sys

# ---- 指令编码（v0.3，27 条）----
OPCODES = {
    "NOP": 0x00, "LDA": 0x01, "STA": 0x02, "ADD": 0x03, "SUB": 0x04,
    "LDI": 0x05, "JMP": 0x06, "JZ": 0x07, "OUT": 0x08, "HLT": 0x0F,
    "INC": 0x09, "DEC": 0x0A, "LDX": 0x0B, "STX": 0x0C, "IN": 0x0D, "JMPX": 0x0E,
    "JC": 0x10, "JNC": 0x11,
    # v0.3 新增
    "ADDI": 0x12, "SUBI": 0x13, "CALL": 0x14, "RET": 0x15,
    "PUSH": 0x16, "POP": 0x17,
    "SETP": 0x18, "LDP": 0x19, "STP": 0x1A, "LDPI": 0x1B,
}

# ---- 三类操作数（决定字节数与编码方式）----
ADDR16 = {"LDA", "STA", "ADD", "SUB", "JMP", "JZ", "LDX", "STX",
          "JMPX", "JC", "JNC", "CALL", "SETP"}
IMM8 = {"LDI", "ADDI", "SUBI"}
IMM16 = {"LDPI"}

MEM_SIZE = 0x4000          # 物理内存 16 KB


def size_of(mn):
    if mn in ADDR16 or mn in IMM16:
        return 3
    if mn in IMM8:
        return 2
    return 1


class AsmError(Exception):
    pass


def parse_int(tok):
    tok = tok.strip()
    if tok.lower().startswith("0x"):
        return int(tok, 16)
    return int(tok, 10)


def eval_expr(expr, labels):
    expr = expr.strip()
    if re.fullmatch(r"0[xX][0-9a-fA-F]+|\d+", expr):
        return parse_int(expr)
    if expr in labels:
        return labels[expr]
    raise AsmError(f"未知操作数: {expr}")


def read_lines(path):
    out = []
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for lineno, raw in enumerate(f, 1):
            text = raw.split(";")[0].rstrip()      # 去注释
            if text.strip():
                out.append((lineno, text.strip()))
    return out


def pass1(lines):
    """算每个标号的地址，顺便算出每行的地址与长度。"""
    labels = {}
    addr = 0
    layout = []           # [(lineno, addr, size, text)]
    for lineno, text in lines:
        m = re.match(r"^([A-Za-z_]\w*):\s*(.*)$", text)
        if m:
            labels[m.group(1)] = addr
            text = m.group(2).strip()
            if not text:
                continue
        parts = text.split(None, 1)
        mn = parts[0].upper()
        arg = parts[1].strip() if len(parts) > 1 else ""

        if mn == "ORG":
            addr = eval_expr(arg, labels)
            layout.append((lineno, addr, 0, text))
            continue
        if mn == "DB":
            n = len([x for x in arg.split(",") if x.strip()])
            layout.append((lineno, addr, n, text))
            addr += n
            continue
        if mn not in OPCODES:
            raise AsmError(f"第 {lineno} 行：未知指令 {mn}")
        size = size_of(mn)
        layout.append((lineno, addr, size, text))
        addr += size
    return labels, layout


def emit(labels, layout):
    """第二遍：生成 (addr, bytes, text) 列表。"""
    out = []
    for lineno, addr, size, text in layout:
        parts = text.split(None, 1)
        mn = parts[0].upper()
        arg = parts[1].strip() if len(parts) > 1 else ""

        if mn == "ORG":
            out.append((addr, [], text))
            continue
        if mn == "DB":
            vals = [eval_expr(x, labels) & 0xFF for x in arg.split(",") if x.strip()]
            out.append((addr, vals, text))
            continue

        code = OPCODES[mn]

        if mn in ADDR16:
            if not arg:
                raise AsmError(f"第 {lineno} 行：{mn} 需要地址操作数")
            val = eval_expr(arg, labels)
            if not (0 <= val <= 0xFFFF):
                raise AsmError(f"第 {lineno} 行：地址越界 0x{val:X}（最大 0xFFFF）")
            if val >= MEM_SIZE:
                raise AsmError(
                    f"第 {lineno} 行：地址 0x{val:04X} 超出物理内存 "
                    f"（0x0000~0x{MEM_SIZE-1:04X}）")
            out.append((addr, [code, val & 0xFF, (val >> 8) & 0xFF], text))

        elif mn in IMM8:
            if not arg:
                raise AsmError(f"第 {lineno} 行：{mn} 需要立即数")
            val = eval_expr(arg, labels)
            if not (0 <= val <= 0xFF):
                raise AsmError(f"第 {lineno} 行：立即数越界 {val}（0~255）")
            out.append((addr, [code, val], text))

        elif mn in IMM16:
            if not arg:
                raise AsmError(f"第 {lineno} 行：{mn} 需要 16 位立即数")
            val = eval_expr(arg, labels)
            if not (0 <= val <= 0xFFFF):
                raise AsmError(f"第 {lineno} 行：16 位立即数越界 0x{val:X}")
            out.append((addr, [code, val & 0xFF, (val >> 8) & 0xFF], text))

        else:
            out.append((addr, [code], text))
    return out


def check_overlap(items):
    """检测代码与数据地址重叠（ORG 回头覆盖已生成的字节）。"""
    end = 0
    for addr, data, text in items:
        if not data:
            continue
        if addr < end:
            raise AsmError(
                f"地址重叠：'{text}' 从 0x{addr:04x} 开始，"
                f"但前面已经用到了 0x{end-1:04x}。把 ORG 改大一点"
            )
        end = addr + len(data)



# ---- 数据访问 vs 代码区 的交叉检查（v0.3 迁移专用）----
DATA_OPS = {"LDA", "STA", "ADD", "SUB", "LDX", "STX"}


def lint_code_overlap(items):
    """警告：数据访问的地址落进了代码区。

    v0.3 让地址指令从 2 字节变 3 字节，代码普遍涨 40~50%，
    原来写在代码后面的变量（如 0x20）可能已经被代码吃掉。
    这类 bug 不会报错，只会让程序跑到"莫名其妙的值"，所以必须主动查。
    """
    # 代码区 = 从 0 开始、连续到第一条 DB（数据）之前的指令范围
    code_end = 0
    for addr, data, text in items:
        mn = text.split(None, 1)[0].upper()
        if mn == "DB":
            break
        if data and mn != "ORG":
            code_end = max(code_end, addr + len(data))

    warns = []
    for addr, data, text in items:
        mn = text.split(None, 1)[0].upper()
        if mn not in DATA_OPS or len(data) != 3:
            continue
        target = data[1] | (data[2] << 8)
        if 0 < target < code_end:
            warns.append(
                f"  ⚠ 0x{addr:04x}: '{text}' 访问 0x{target:04x}，"
                f"但代码占用了 0x0000~0x{code_end-1:04x}（会互相覆盖）")
    return warns

def write_hex(path, items):
    """写 .hex。**绝不写任何注释** —— Gowin 的 $readmemh 遇到 // 会静默失败。"""
    lines = []
    expected = 0
    for addr, data, _ in items:
        if not data:
            continue
        if addr != expected:
            lines.append(f"@{addr:04x}")
        for b in data:
            lines.append(f"{b:02x}")
        expected = addr + len(data)
    body = "\n".join(lines) + "\n"
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(body)
    validate_hex(path)


def validate_hex(path):
    """读回校验：只允许 `xx`（两位十六进制）或 `@xxxx`（地址跳转）。

    这条自检是为了防 Gowin 综合的静默失败：
      readmemh 失败 → mem 全 0 → CPU 狂跑 NOP → 上板 LED 乱亮
    """
    ok_byte = re.compile(r"^[0-9a-fA-F]{2}$")
    ok_addr = re.compile(r"^@[0-9a-fA-F]{4}$")
    with open(path, "r", encoding="utf-8") as f:
        for lineno, raw in enumerate(f, 1):
            line = raw.strip()
            if not line:
                continue
            if not (ok_byte.match(line) or ok_addr.match(line)):
                raise AsmError(
                    f"{path}:{lineno} 出现了非法行 {line!r}。"
                    f"hex 里只能有两位十六进制或 @地址（不能有注释）"
                )


def write_listing(path, items, src):
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("ADDR  BYTES            SOURCE\n")
        f.write("----  -----------------  ----------------------------------\n")
        for addr, data, text in items:
            bs = " ".join(f"{b:02x}" for b in data) if data else "  "
            f.write(f"{addr:04x}  {bs:<17}  {text}\n")


def main(argv):
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    if len(argv) < 2:
        print(__doc__)
        return 1
    src = argv[1]
    out_hex = None
    out_lst = None
    if "-o" in argv:
        out_hex = argv[argv.index("-o") + 1]
    if "-l" in argv:
        out_lst = argv[argv.index("-l") + 1]
    if not out_hex:
        out_hex = src.rsplit(".", 1)[0] + ".hex"

    lines = read_lines(src)
    labels, layout = pass1(lines)
    items = emit(labels, layout)

    check_overlap(items)
    write_hex(out_hex, items)
    if out_lst:
        write_listing(out_lst, items, src)

    warns = lint_code_overlap(items)
    for w in warns:
        print(w)

    total = sum(len(d) for _, d, _ in items)
    print(f"汇编完成: {src}")
    print(f"  标号: {len(labels)} 个  ->  "
          + ", ".join(f"{k}=0x{v:04x}" for k, v in labels.items()))
    print(f"  字节: {total}")
    print(f"  输出: {out_hex}" + (f"  /  {out_lst}" if out_lst else ""))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except AsmError as e:
        print(f"错误: {e}")
        sys.exit(2)