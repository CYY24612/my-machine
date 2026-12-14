# run_ref.ps1 —— 只跑参考模型，不跑 RTL
#
# 为什么需要它：ISA v0.3 改模期间（D1~D5），RTL 还是 v0.2，
#              run.sh 里 RTL 那几段必然是红的。这个脚本只验证"模型语义"。
# 新增：失败时把真实报错打出来；模型还没实现的新指令对应的测试自动跳过。

$ErrorActionPreference = 'Continue'
Set-Location $PSScriptRoot

# 模型当前实现了哪些指令（决定进阶测试跑不跑）
$model = [System.IO.File]::ReadAllText("$PSScriptRoot\cpu_ref.py")
$hasCall = $model -match '\bCALL\s*='
$hasPtr  = $model -match '\bLDPI\s*='

# 程序名 : 期望 A
$tests = @(
    @('add',              8,  $true),
    @('sum10',            55, $true),
    @('mul',              42, $true),
    @('array_sum',        15, $true),
    @('array_fill',        9, $true),
    @('jumpx_test',       42, $true),
    @('carry_test',       89, $true),
    @('call_ret_test',    89, $hasCall),
    @('nested_call_test', 89, $hasCall),
    @('push_pop_test',    89, $hasCall),
    @('ptr_test',          0, $hasPtr)
)

$pass = 0; $fail = 0; $skip = 0
foreach ($t in $tests) {
    $n = $t[0]; $e = $t[1]; $ready = $t[2]
    if (-not (Test-Path "programs\$n.asm") -or -not $ready) { $skip++; continue }

    $o = & python "tools\asm.py" "programs\$n.asm" -o "programs\$n.hex" -l "programs\$n.lst" 2>&1
    if ($LASTEXITCODE -ne 0) {
        "  ASM-ERR  $n   " + (($o | Select-String '错误').Line)
        $fail++
        continue
    }

    $r = & python "cpu_ref.py" "programs\$n.hex" --expect $e 2>&1
    $last = ($r | Select-Object -Last 1)
    if ($last -eq 'PASS') {
        "  PASS     $n  (A=$e)"
        $pass++
    } else {
        "  FAIL     $n  (期望 A=$e)"
        $err = ($r | Select-String -Pattern 'Error|Traceback' | Select-Object -First 1)
        if ($err) { "           → $($err.Line.Trim())" }
        elseif ($last) { "           → $($last.Trim())" }
        $fail++
    }
}

""
"=============================================="
"  通过 $pass，失败 $fail，跳过 $skip（文件没写 / 指令还没进模型）"
"=============================================="
if ($fail -gt 0) { exit 1 }