module 驱动.查找路径;

import std.file : exists, getcwd, isDir, isFile, thisExePath;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName;
import std.process : environment;

import 公共.目标模型 : 编译目标;

private string 规范化目录(string 目录)
{
    return buildNormalizedPath(absolutePath(目录));
}

/// 按候选顺序寻找包含指定入口文件的目录，返回规范化绝对路径。
private string 首个有效目录(string[] 候选, string 入口文件名)
{
    foreach (候选目录; 候选)
    {
        if (候选目录.length == 0)
            continue;
        const 入口 = buildPath(候选目录, 入口文件名);
        if (exists(入口) && isFile(入口))
            return 规范化目录(候选目录);
    }
    return "";
}

/// 先查环境变量指定的标准库目录，再查源文件目录、可执行文件相邻目录与当前目录。
string[] 搜索路径(string 源文件)
{
    string[] 路;
    auto 环境 = environment.get("YAYAN_STDLIB");
    if (环境.length == 0)
        环境 = environment.get("雅言标准库");
    if (环境.length > 0)
        路 ~= 环境;
    路 ~= absolutePath(源文件).dirName;
    auto 程序目录 = thisExePath.dirName;
    路 ~= buildPath(程序目录, "..", "标准库");
    路 ~= buildPath(程序目录, "标准库");
    路 ~= buildPath(程序目录, "..", "share", "雅言", "标准库");
    路 ~= buildPath(getcwd(), "标准库");
    return 路;
}

/// 按环境变量、编译器相邻目录、当前工作目录及其上级的顺序定位运行库雅言源码根目录。
string 定位运行库根()
{
    foreach (变量名; ["YAYAN_RUNTIME", "雅言运行库"])
    {
        const 指定 = environment.get(变量名);
        if (指定.length == 0)
            continue;
        auto 候选 = [指定, buildPath(指定, "雅言")];
        auto 找到 = 首个有效目录(候选, "运行库.雅");
        if (找到.length > 0)
            return 找到;
    }

    const 程序目录 = dirName(thisExePath());
    const string[] 相邻候选 = [
        buildPath("..", "运行库", "雅言"),
        buildPath("运行库", "雅言"),
        buildPath("..", "share", "雅言", "运行库", "雅言"),
    ];
    string[] 相邻绝对;
    foreach (相对; 相邻候选)
        相邻绝对 ~= buildPath(程序目录, 相对);
    auto 找到 = 首个有效目录(相邻绝对, "运行库.雅");
    if (找到.length > 0)
        return 找到;

    auto 当前 = getcwd();
    while (当前.length > 0)
    {
        const 候选 = buildPath(当前, "运行库", "雅言");
        const 入口 = buildPath(候选, "运行库.雅");
        if (exists(入口) && isFile(入口))
            return 规范化目录(候选);
        const 上级 = dirName(当前);
        if (上级.length == 0 || 上级 == 当前)
            break;
        当前 = 上级;
    }

    throw new Exception("找不到运行库源码目录“运行库/雅言”。可用环境变量“YAYAN_RUNTIME”或“雅言运行库”指定运行库目录。");
}

private bool 是平台模块目录(string 目录)
{
    if (目录.length == 0 || !exists(目录) || !isDir(目录))
        return false;
    const 入口 = buildPath(目录, "平台.雅");
    return exists(入口) && isFile(入口);
}

/// 先找“平台/系统/架构”，其中没有“平台.雅”时退化到“平台/系统”。
private string 选择带架构目录(string 平台根, string 系统目录名, string 架构)
{
    const 系统根 = buildPath(平台根, 系统目录名);
    const 架构目录 = buildPath(系统根, 架构);
    auto 候选 = [架构目录, 系统根];
    foreach (目录; 候选)
    {
        if (是平台模块目录(目录))
            return 规范化目录(目录);
    }
    throw new Exception("找不到平台适配模块目录“" ~ 架构目录 ~ "”。");
}

/// 按目标平台在运行库根目录同级的“平台”目录中选择适配模块目录。
string 定位平台目录(string 运行库根, 编译目标 目标)
{
    const 平台根 = buildPath(dirName(运行库根), "平台");
    switch (目标.系统)
    {
        case "windows":
        {
            const 目录 = buildPath(平台根, "Windows");
            if (是平台模块目录(目录))
                return 规范化目录(目录);
            throw new Exception("找不到平台适配模块目录“" ~ 目录 ~ "”。");
        }
        case "linux":
            return 选择带架构目录(平台根, "Linux", 目标.架构);
        case "macos":
            return 选择带架构目录(平台根, "MacOS", 目标.架构);
        case "baremetal":
        {
            const 目录 = buildPath(平台根, "BareMetal");
            if (是平台模块目录(目录))
                return 规范化目录(目录);
            throw new Exception("找不到平台适配模块目录“" ~ 目录 ~ "”。");
        }
        default:
            throw new Exception("找不到平台适配模块目录：未知目标系统“" ~ 目标.系统 ~ "”。");
    }
}
