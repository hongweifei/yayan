param(
    [string]$雅言 = (Join-Path $PSScriptRoot "..\..\构建\雅言.exe")
)

$根 = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$快照目录 = Join-Path $PSScriptRoot "快照"
$utf8 = New-Object Text.UTF8Encoding($false)
$样例 = @("语法总览", "英文", "日文", "伪中国语")

foreach ($名 in $样例) {
    $源 = Join-Path (Join-Path $根 "示例") ($名 + ".雅")
    $输出 = (& $雅言 语法树 $源 2>&1) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "生成语法树失败：$名"
    }
    $目标 = Join-Path $快照目录 ($名 + ".json")
    [IO.File]::WriteAllText($目标, $输出, $utf8)
    Write-Output "已更新：$目标"
}
