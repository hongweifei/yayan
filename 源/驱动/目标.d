module 驱动.目标;

import std.algorithm : sort, startsWith;
import std.array : join;

/// 构建机所在的系统与架构，宿主目标由此拼出。
version (Windows)
    enum 宿主系统 = "windows";
else version (OSX)
    enum 宿主系统 = "macos";
else
    enum 宿主系统 = "linux";

version (AArch64)
    enum 宿主架构 = "arm64";
else
    enum 宿主架构 = "x86_64";

/// 编译目标：名称形如“系统-架构”。三元组用于 `zig cc -target`，
/// 后缀给可执行文件命名，交叉与裸机分别标记两类非宿主目标。
struct 编译目标
{
    string 名;
    string 三元组;
    string 后缀;
    bool 交叉;
    bool 裸机;

    bool 是宿主() const
    {
        return !交叉 && !裸机;
    }
}

private immutable string[string] 三元组表 = [
    "windows-x86_64": "x86_64-windows-gnu",
    "windows-aarch64": "aarch64-windows-gnu",
    "linux-x86_64": "x86_64-linux-gnu",
    "linux-aarch64": "aarch64-linux-gnu",
    "macos-x86_64": "x86_64-macos",
    "macos-arm64": "aarch64-macos",
];

/// 宿主目标名，例如 windows-x86_64。
string 宿主目标名()
{
    return 宿主系统 ~ "-" ~ 宿主架构;
}

/// 可用目标名，用于帮助与错误提示。
string 可用目标文本()
{
    string[] 名;
    foreach (k, _; 三元组表)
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
        裸机目标.裸机 = true;
        return 裸机目标;
    }
    auto 三元组 = 名 in 三元组表;
    if (三元组 is null)
        throw new Exception("未知的编译目标“" ~ 名 ~ "”。可用目标：宿主、裸机、" ~
            可用目标文本() ~ "。");
    编译目标 结果;
    结果.名 = 名;
    结果.三元组 = *三元组;
    结果.后缀 = 名.startsWith("windows") ? ".exe" : "";
    结果.交叉 = 名 != 宿主目标名();
    return 结果;
}

/// 目标名是否属于已知平台。
bool 是已知目标(string 名)
{
    return 名 == "宿主" || 名 == "裸机" || (名 in 三元组表) !is null;
}
