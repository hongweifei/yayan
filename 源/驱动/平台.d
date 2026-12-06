module 驱动.平台;

import std.algorithm : splitter;
import std.file : exists, isFile;
import std.path : buildPath, stripExtension;
import std.process : environment;

version (Windows)
    enum 是Windows = true;
else
    enum 是Windows = false;

/// 当前平台可执行文件的后缀。Windows 使用“.exe”，其余平台为空串。
string 可执行后缀()
{
    return 是Windows ? ".exe" : "";
}

/// 当前平台 PATH 环境变量的目录分隔符。
string 路径分隔符()
{
    return 是Windows ? ";" : ":";
}

/// 源文件未指定输出名时的默认可执行文件路径。
string 默认可执行文件(string 源文件)
{
    return stripExtension(源文件) ~ 可执行后缀();
}

/// 在 PATH 中查找一个命令，返回绝对路径；找不到时返回空串。
string 查程序(string 名)
{
    auto 路 = environment.get("PATH");
    if (路.length == 0)
        return "";
    auto 文件名 = 名 ~ 可执行后缀();
    foreach (d; 路.splitter(是Windows ? ';' : ':'))
    {
        auto 目录 = d;
        if (目录.length >= 2 && 目录[0] == '"' && 目录[$ - 1] == '"')
            目录 = 目录[1 .. $ - 1];
        if (目录.length == 0)
            continue;
        auto p = buildPath(目录, 文件名);
        if (exists(p) && isFile(p))
            return p;
    }
    return "";
}
