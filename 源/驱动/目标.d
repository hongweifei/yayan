module 驱动.目标;

import std.algorithm : sort;
import std.array : join;

/// 构建机所在的系统与架构，宿主目标由此拼出。
version (Windows)
    enum 宿主系统 = "windows";
else version (OSX)
    enum 宿主系统 = "macos";
else
    enum 宿主系统 = "linux";

version (AArch64)
{
    version (OSX)
        enum 宿主架构 = "arm64";
    else
        enum 宿主架构 = "aarch64";
}
else
    enum 宿主架构 = "x86_64";

/// 单个目标的完整描述：编译三元组、指令集架构、操作系统、可执行格式与平台运行库目录。
struct 目标规格
{
    string 三元组;
    string 架构;
    string 系统;
    string 格式;
    string 平台目录;
}

/// 编译目标：名称形如“系统-架构”。字段描述目标三元组、架构、操作系统、可执行格式与平台目录。
struct 编译目标
{
    string 名;
    string 三元组;
    string 架构;
    string 系统;
    string 格式;
    string 后缀;
    string 平台目录;
    bool 交叉;
    bool 裸机;

    bool 是宿主() const
    {
        return !交叉 && !裸机;
    }
}

private immutable 目标规格[string] 目标表 = [
    "windows-x86_64": 目标规格("x86_64-windows-gnu", "x86_64", "windows", "PE32+", "Windows"),
    "windows-aarch64": 目标规格("aarch64-windows-gnu", "aarch64", "windows", "PE32+", "Windows"),
    "linux-x86_64": 目标规格("x86_64-linux-gnu", "x86_64", "linux", "ELF64", "Linux"),
    "linux-aarch64": 目标规格("aarch64-linux-gnu", "aarch64", "linux", "ELF64", "Linux"),
    "macos-x86_64": 目标规格("x86_64-macos", "x86_64", "macos", "Mach-O 64", "MacOS"),
    "macos-arm64": 目标规格("aarch64-macos", "aarch64", "macos", "Mach-O 64", "MacOS"),
];

private immutable 目标规格 裸机规格 =
    目标规格("x86_64-unknown-none", "x86_64", "baremetal", "ELF64", "BareMetal");

/// 宿主目标名，例如 windows-x86_64。
string 宿主目标名()
{
    return 宿主系统 ~ "-" ~ 宿主架构;
}

/// 可用目标名，用于帮助与错误提示。
string 可用目标文本()
{
    string[] 名;
    foreach (k, _; 目标表)
        名 ~= k;
    名.sort;
    return 名.join("、");
}

/// 解析目标名。“宿主”与空串按构建机取默认目标，
/// “裸机”是 x86_64 的 Limine 目标，其余按“系统-架构”表解析。
编译目标 解析目标(string 名)
{
    if (名.length == 0 || 名 == "宿主")
        名 = 宿主目标名();
    if (名 == "裸机")
    {
        编译目标 裸机目标;
        裸机目标.名 = "裸机";
        裸机目标.三元组 = 裸机规格.三元组;
        裸机目标.架构 = 裸机规格.架构;
        裸机目标.系统 = 裸机规格.系统;
        裸机目标.格式 = 裸机规格.格式;
        裸机目标.平台目录 = 裸机规格.平台目录;
        裸机目标.后缀 = ".elf";
        裸机目标.裸机 = true;
        return 裸机目标;
    }
    auto 规格 = 名 in 目标表;
    if (规格 is null)
        throw new Exception("未知的编译目标“" ~ 名 ~ "”。可用目标：宿主、裸机、" ~
            可用目标文本() ~ "。");
    编译目标 结果;
    结果.名 = 名;
    结果.三元组 = 规格.三元组;
    结果.架构 = 规格.架构;
    结果.系统 = 规格.系统;
    结果.格式 = 规格.格式;
    结果.平台目录 = 规格.平台目录;
    结果.后缀 = 规格.系统 == "windows" ? ".exe" : "";
    结果.交叉 = 名 != 宿主目标名();
    return 结果;
}

/// 目标名是否属于已知平台。
bool 是已知目标(string 名)
{
    return 名 == "宿主" || 名 == "裸机" || (名 in 目标表) !is null;
}
