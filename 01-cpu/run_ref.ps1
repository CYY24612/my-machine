# run_ref.ps1 —— 只跑参考模型，不跑 RTL
#
# 为什么需要它：ISA v0.3 改模期间（D1~D5），RTL 还是 v0.2，
#              run.sh 里 RTL 那几段必然是红的。这个脚本只验证"模型语义"。
# 什么时候全绿：D3 之后（操作数宽度和 ADDI/SUBI 都进模型了）。

$ErrorActionPreference = 'Continue'
Set-Location $PSScriptRoot

# 程序名 : 期望 A
$tests = @(
    @('add',              8),
    @('sum10',           55),
    @('mul',             42),
    @('array_sum',       15),
    @('array_fill',       9),
    @('jumpx_test',      42),
    @('carry_test',      89),
    @('call_ret_test',   89),
    @('nested_call_test',89),
    @('push_pop_test',   89),
    @('ptr_test',         0)
)

$pass = 0; $fail = 0; $skip = 0
foreach ($t in $tests) {
    $n = $t[0]; $e = $t[1]
    if (-not (Test-Path "programs\$n.asm")) { $skip++; continue }

    $o = & python "tools\asm.py" "programs\$n.asm" -o "programs\$n.hex" -l "programs\$n.lst" 2>&1
    if ($LASTEXITCODE -ne 0) {
        "  ASM-ERR  $n   " + (($o | Select-String '错误').Line)
        $fail++
        continue
    }

    $r = & python "cpu_ref.py" "programs\$n.hex" --expect $e 2>&1 | Select-Object -Last 1
    if ($r -eq 'PASS') {
        "  PASS     $n  (A=$e)"
        $pass++
    } else {
        "  FAIL     $n  (期望 A=$e)"
        $fail++
    }
}

""
"=============================================="
"  通过 $pass，失败 $fail，跳过 $skip（文件还没写）"
"=============================================="
if ($fail -gt 0) { exit 1 }