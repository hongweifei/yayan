module 公共.主机平台;

import std.algorithm : splitter;
import std.file : exists, isFile;
import std.path : buildPath;
import std.process : environment;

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

enum 是Windows = 宿主系统 == "windows";

/// 按目标操作系统返回可执行文件后缀。
string 可执行后缀(string 系统)
{
    if (系统 == "windows")
        return ".exe";
    if (系统 == "baremetal")
        return ".elf";
    return "";
}

/// 当前宿主平台可执行文件的后缀。
string 可执行后缀()
{
    return 可执行后缀(宿主系统);
}

/// 判断路径是否为已存在的文件。
bool 是文件(string 路径)
{
    return 路径.length > 0 && exists(路径) && isFile(路径);
}

/// 在 PATH 中查找程序，找不到时返回空串。
string 查找程序(string 名)
{
    auto 路径 = environment.get("PATH");
    if (路径.length == 0)
        return "";
    const 文件名 = 名 ~ 可执行后缀();
    const 分隔 = 是Windows ? ';' : ':';
    foreach (目录项; 路径.splitter(分隔))
    {
        auto 目录 = 目录项;
        if (目录.length >= 2 && 目录[0] == '"' && 目录[$ - 1] == '"')
            目录 = 目录[1 .. $ - 1];
        if (目录.length == 0)
            continue;
        auto 候选 = buildPath(目录, 文件名);
        if (是文件(候选))
            return 候选;
    }
    return "";
}
