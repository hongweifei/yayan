module 公共.目标模型;

import std.algorithm : sort, startsWith;
import std.array : join;

import 公共.主机平台 : 可执行后缀;
public import 公共.主机平台 : 宿主系统, 宿主架构;

/// 指令集架构。
enum 架构类型 : ubyte
{
    x86_64,
    aarch64,
}

/// 目标操作系统。
enum 系统类型 : ubyte
{
    windows,
    linux,
    macos,
    baremetal,
}

/// 可执行文件格式。
enum 格式类型 : ubyte
{
    PE32Plus,
    ELF64,
    MachO64,
}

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

/// 当前构建机的完整宿主目标。
编译目标 宿主目标()
{
    return 解析目标(宿主目标名());
}

/// 按平台名推断可执行文件后缀，兼容“系统-架构”与既有平台前缀写法。
string 目标名后缀(string 名)
{
    if (名 == "宿主")
        return 可执行后缀(宿主系统);
    if (名.startsWith("windows"))
        return 可执行后缀("windows");
    if (名 == "裸机")
        return 可执行后缀("baremetal");
    return "";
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

/// 把目标架构名映射为架构枚举。
架构类型 映射架构(string 架构)
{
    switch (架构)
    {
        case "x86_64": return 架构类型.x86_64;
        case "aarch64": return 架构类型.aarch64;
        default: throw new Exception("编译目标：未知目标架构“" ~ 架构 ~ "”。");
    }
}

/// 把目标系统名映射为系统枚举。
系统类型 映射系统(string 系统)
{
    switch (系统)
    {
        case "windows": return 系统类型.windows;
        case "linux": return 系统类型.linux;
        case "macos": return 系统类型.macos;
        case "baremetal": return 系统类型.baremetal;
        default: throw new Exception("编译目标：未知目标系统“" ~ 系统 ~ "”。");
    }
}

/// 把目标格式名映射为格式枚举。
格式类型 映射格式(string 格式)
{
    switch (格式)
    {
        case "PE32+": return 格式类型.PE32Plus;
        case "ELF64": return 格式类型.ELF64;
        case "Mach-O 64": return 格式类型.MachO64;
        default: throw new Exception("编译目标：未知可执行文件格式“" ~ 格式 ~ "”。");
    }
}

/// 解析目标名。“宿主”与空串按构建机取默认目标，
/// “裸机”是 x86_64 裸机 ELF 目标，其余按“系统-架构”表解析。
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
        裸机目标.后缀 = 可执行后缀(裸机规格.系统);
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
    结果.后缀 = 可执行后缀(规格.系统);
    结果.交叉 = 名 != 宿主目标名();
    return 结果;
}
