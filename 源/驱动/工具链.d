module 驱动.工具链;

import std.algorithm : startsWith;
import std.file : exists;
import std.path : baseName;
import std.string : toLower;

import 驱动.平台 : 查程序;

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
string[] 编译命令(编译器 编, string C文件, string 输出)
{
    switch (编.类型)
    {
        case "clang":
        case "gcc":
        {
            string[] 命令 = [编.路径, "-std=c11", "-O2", "-o", 输出, C文件];
            version (Posix)
                命令 ~= "-lm";
            return 命令;
        }
        case "tcc":
            return [编.路径, "-o", 输出, C文件];
        case "cl":
            return [编.路径, "/nologo", "/O2", "/utf-8", C文件, "/Fe:" ~ 输出];
        default:
            return null;
    }
}
