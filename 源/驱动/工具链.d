module 驱动.工具链;

import std.algorithm : startsWith;
import std.file : exists;
import std.path : baseName;
import std.string : toLower;

import 驱动.构建模式 : 构建模式;
import 驱动.平台 : 查程序;
import 驱动.目标 : 编译目标;

/// 已找到的 C 编译器及其驱动类型。
struct 编译器
{
    string 路径;
    string 类型;
}

/// 从可执行文件名判断编译器驱动类型。
private string 编译器类型(string 路径)
{
    auto 名 = baseName(路径).toLower;
    if (名.startsWith("clang"))
        return "clang";
    if (名 == "cl" || 名 == "cl.exe")
        return "cl";
    if (名 == "tcc" || 名 == "tcc.exe")
        return "tcc";
    return "gcc";
}

/// 按 clang、gcc、cc、tcc、cl 的顺序查找 C 编译器。
编译器 找C编译器()
{
    foreach (名; ["clang", "gcc", "cc", "tcc"])
    {
        auto p = 查程序(名);
        if (p.length > 0)
            return 编译器(p, 编译器类型(p));
    }
    version (Windows)
    {
        auto 已知 = `C:\Program Files\LLVM\bin\clang.exe`;
        if (exists(已知))
            return 编译器(已知, "clang");
        auto cl = 查程序("cl");
        if (cl.length > 0)
            return 编译器(cl, "cl");
    }
    return 编译器.init;
}

/// 按编译器类型生成调用参数。
/// 按目标选择 C 编译器：宿主按顺序查找本机编译器，交叉目标使用 zig 的 C 驱动。
编译器 找编译工具(编译目标 目标)
{
    if (!目标.交叉)
        return 找C编译器();
    auto zig = 查程序("zig");
    if (zig.length == 0)
        throw new Exception("交叉编译到“" ~ 目标.名 ~ "”需要 zig，当前 PATH 中找不到。");
    return 编译器(zig, "zig");
}

/// 按编译器类型生成调用参数。交叉目标用 zig 的 -target 指定平台。
string[] 编译命令(编译器 编, string C文件, string 输出,
    构建模式 模式 = 构建模式.标准, 编译目标 目标 = 编译目标.init)
{
    switch (编.类型)
    {
        case "zig":
        {
            string[] 命令 = [编.路径, "cc", "-target", 目标.三元组, "-std=c11"];
            if (模式 == 构建模式.调试)
                命令 ~= ["-g", "-O0"];
            else
                命令 ~= "-O2";
            if (模式 == 构建模式.发布)
                命令 ~= "-DYY_NDEBUG";
            命令 ~= ["-o", 输出, C文件];
            return 命令;
        }
        case "clang":
        case "gcc":
        {
            string[] 命令 = [编.路径, "-std=c11"];
            if (模式 == 构建模式.调试)
                命令 ~= ["-g", "-O0"];
            else
                命令 ~= "-O2";
            if (模式 == 构建模式.发布)
                命令 ~= "-DYY_NDEBUG";
            version (Windows)
            {
                // Windows 默认栈只有一 MiB，递归稍深就会触到栈底；提高到八 MiB。
                if (编.类型 == "clang" && 目标.名.startsWith("windows"))
                    命令 ~= "-Wl,/STACK:8388608";
            }
            命令 ~= ["-o", 输出, C文件];
            version (Posix)
                命令 ~= "-lm";
            return 命令;
        }
        case "tcc":
        {
            string[] 命令 = [编.路径];
            if (模式 == 构建模式.调试)
                命令 ~= "-g";
            if (模式 == 构建模式.发布)
                命令 ~= "-DYY_NDEBUG";
            命令 ~= ["-o", 输出, C文件];
            return 命令;
        }
        case "cl":
        {
            string[] 命令 = [编.路径, "/nologo"];
            if (模式 == 构建模式.调试)
                命令 ~= ["/Zi", "/Od"];
            else
                命令 ~= "/O2";
            if (模式 == 构建模式.发布)
                命令 ~= "/DYY_NDEBUG";
            命令 ~= ["/utf-8", C文件, "/Fe:" ~ 输出];
            return 命令;
        }
        default:
            return null;
    }
}
