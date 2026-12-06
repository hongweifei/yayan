# 构建雅言编译器：由 D 源码生成 构建\雅言（Windows 为 构建\雅言.exe）
# 用法：pwsh -File 构建.ps1 [-Dmd <dmd 路径>]

param(
    [string]$Dmd = ""
)

$ErrorActionPreference = "Stop"
$根 = Split-Path -Parent $MyInvocation.MyCommand.Path
$源目录 = Join-Path $根 "源"
$运行库 = Join-Path (Join-Path $根 "运行库") "雅言运行库.c"
$运行库模块 = Join-Path (Join-Path (Join-Path $源目录 "后端") "C") "运行库.d"
$工具 = Join-Path (Join-Path $根 "工具") "生成运行库模块.d"
$构建目录 = Join-Path $根 "构建"
$对象目录 = Join-Path $构建目录 "对象"
$后缀 = if ([IO.Path]::DirectorySeparatorChar -eq '\') { ".exe" } else { "" }
$输出 = Join-Path $构建目录 ("雅言" + $后缀)

if (-not (Test-Path -LiteralPath $构建目录)) { New-Item -ItemType Directory -Path $构建目录 | Out-Null }
if (-not (Test-Path -LiteralPath $对象目录)) { New-Item -ItemType Directory -Path $对象目录 | Out-Null }
$运行库模块目录 = Split-Path -Parent $运行库模块
if (-not (Test-Path -LiteralPath $运行库模块目录)) { New-Item -ItemType Directory -Path $运行库模块目录 | Out-Null }

if (-not $Dmd) {
    $命令 = Get-Command dmd -ErrorAction SilentlyContinue
    if ($命令) {
        $Dmd = $命令.Source
    } elseif ([IO.Path]::DirectorySeparatorChar -eq '\' -and (Test-Path -LiteralPath "C:\BuildTools\D\dmd2\windows\bin64\dmd.exe")) {
        $Dmd = "C:\BuildTools\D\dmd2\windows\bin64\dmd.exe"
    } elseif ([IO.Path]::DirectorySeparatorChar -eq '\' -and (Test-Path -LiteralPath "C:\D\dmd2\windows\bin\dmd.exe")) {
        $Dmd = "C:\D\dmd2\windows\bin\dmd.exe"
    } else {
        throw "未找到 dmd。请安装 DMD，或用 -Dmd 指定 D 编译器路径。"
    }
}

Write-Output "使用 D 编译器：$Dmd"

# 把 C 运行库嵌入为 D 模块，保证编译器是单个可执行文件。
$工具程序 = Join-Path $对象目录 ("生成运行库模块" + $后缀)
& $Dmd $工具 "-of$工具程序" "-od$对象目录" "-O" "-release"
if ($LASTEXITCODE -ne 0) {
    throw "编译运行库生成工具失败，退出码 $LASTEXITCODE。"
}
& $工具程序 $运行库 $运行库模块
if ($LASTEXITCODE -ne 0) {
    throw "生成运行库模块失败，退出码 $LASTEXITCODE。"
}

$源文件 = Get-ChildItem -LiteralPath $源目录 -Recurse -Filter *.d | ForEach-Object { $_.FullName }

& $Dmd @源文件 "-I$源目录" "-of$输出" "-od$对象目录" "-O" "-release"
if ($LASTEXITCODE -ne 0) {
    throw "D 编译失败，退出码 $LASTEXITCODE。"
}

Write-Output "构建完成：$输出"
