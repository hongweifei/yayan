module 驱动.项目.依赖解析;

import std.algorithm.searching : canFind;
import std.algorithm.sorting : sort;
import std.file : exists, getcwd, isDir, isFile;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, extension;
import std.string : strip;

import 公共.主机平台 : 可执行后缀;
import 前端.语言.目录 : 取语言配置;
import 驱动.项目锁 : 校验锁文件;
import 驱动.版本 : 解析版本号, 版本号, 校验版本约束, 版本满足;
import 驱动.项目模型;
import 驱动.项目.布局;
import 驱动.项目.清单读取 : 读取清单数据, 清单摘要;

private bool 是通配约束(string 约束)
{
    auto 规范 = 约束.strip;
    return 规范.length == 0 || 规范 == "*";
}

private string 依赖环文本(string[] 栈, string 包名)
{
    size_t 起点;
    foreach (序号, 名; 栈)
    {
        if (名 == 包名)
        {
            起点 = 序号;
            break;
        }
    }
    string 文本;
    foreach (序号, 名; 栈)
    {
        if (序号 < 起点)
            continue;
        if (文本.length > 0)
            文本 ~= " -> ";
        文本 ~= 名;
    }
    if (文本.length > 0)
        文本 ~= " -> ";
    文本 ~= 包名;
    return 文本;
}

private string[] 解析路径列表(string 根, string[] 列表)
{
    string[] 结果;
    foreach (路径; 列表)
        结果 ~= 项目路径(根, 路径);
    return 结果;
}

private 依赖声明[] 绝对化依赖(string 根, 依赖声明[] 声明)
{
    foreach (ref 项; 声明)
        项.路径 = 项目路径(根, 项.路径);
    return 声明;
}

/// 解析一个依赖声明，返回实际包名。已解析的包只校验路径与版本，不重复递归。
private string 解析一个依赖(ref 项目配置 项目, 依赖声明 声明, string[] 栈)
{
    auto 根 = buildNormalizedPath(absolutePath(声明.路径));
    if (!exists(根) || !isDir(根))
        throw new Exception("找不到依赖“" ~ 声明.名称 ~ "”：“" ~ 根 ~ "”。");

    auto 清单 = 项目清单路径(根);
    string 包名 = 声明.名称;
    string 版本;
    string[] 模块路径 = [源码目录路径(根), 模块目录路径(根)];
    依赖声明[] 子依赖;
    string 摘要;
    bool 公开全部 = true;
    string[] 公开模块;
    if (exists(清单) && isFile(清单))
    {
        auto 数据 = 读取清单数据(清单, false);
        包名 = 数据.名称;
        版本 = 数据.版本;
        模块路径 = 解析路径列表(根, 数据.模块路径);
        子依赖 = 绝对化依赖(根, 数据.依赖);
        摘要 = 清单摘要(清单);
        公开全部 = 数据.公开全部;
        公开模块 = 数据.公开模块;
    }
    else if (!是通配约束(声明.版本约束))
        throw new Exception("依赖“" ~ 声明.名称 ~ "”缺少项目清单，无法校验版本约束“" ~
            声明.版本约束 ~ "”。");

    if (包名 != 声明.名称)
        throw new Exception("依赖“" ~ 声明.名称 ~ "”的清单名称为“" ~ 包名 ~ "”，与依赖名不一致。");
    if (包名 == 项目.名称)
        throw new Exception("依赖“" ~ 包名 ~ "”不能与项目名相同。");
    if (栈.canFind(包名))
        throw new Exception("依赖环：" ~ 依赖环文本(栈, 包名));

    if (版本.length == 0 && !是通配约束(声明.版本约束))
        throw new Exception("依赖“" ~ 包名 ~ "”的项目清单缺少有效版本，无法满足“" ~
            声明.版本约束 ~ "”。");
    if (版本.length > 0)
    {
        string 错误;
        if (!版本满足(声明.版本约束, 版本, 错误))
            throw new Exception("依赖“" ~ 包名 ~ "”的" ~ 错误);
    }

    if (包名 in 项目.依赖表)
    {
        auto 已有 = 项目.依赖表[包名];
        if (已有.根目录 != 根)
            throw new Exception("依赖“" ~ 包名 ~ "”解析到两个目录：\n  " ~
                已有.根目录 ~ "\n  " ~ 根);
        if (已有.版本 != 版本)
            throw new Exception("依赖“" ~ 包名 ~ "”解析到两个版本：“" ~
                已有.版本 ~ "”与“" ~ 版本 ~ "”。");
        return 包名;
    }

    项目.依赖表[包名] = 依赖包(包名, 版本, 根, 清单, 摘要, 模块路径, [],
        公开全部, 公开模块);
    auto 当前 = 项目.依赖表[包名];
    auto 子栈 = 栈 ~ 包名;
    foreach (子; 子依赖)
    {
        auto 子名 = 解析一个依赖(项目, 子, 子栈);
        if (!当前.依赖名.canFind(子名))
            当前.依赖名 ~= 子名;
    }
    项目.依赖表[包名] = 当前;
    return 包名;
}

/// 读取项目清单。入口必须存在；测试入口可以在清单中省略。
/// 默认校验已有锁文件并解析依赖；清理命令可以关闭依赖解析。
项目配置 读项目(string 清单路径, bool 校验锁 = true, bool 解析依赖 = true)
{
    auto 清单 = buildNormalizedPath(absolutePath(清单路径));
    if (!exists(清单) || !isFile(清单))
        throw new Exception("找不到项目清单：“" ~ 清单 ~ "”。");

    auto 数据 = 读取清单数据(清单, true);
    try
        取语言配置(数据.语言);
    catch (Exception e)
        throw new Exception("项目清单：" ~ e.msg);

    项目配置 项目;
    项目.清单 = 清单;
    项目.根目录 = 项目根目录(清单);
    项目.锁文件 = 锁文件路径(项目.根目录);
    项目.构建目录 = 构建目录路径(项目.根目录);
    项目.名称 = 数据.名称;
    项目.版本 = 数据.版本;
    项目.语言 = 数据.语言;
    项目.后端 = 数据.后端;

    项目.入口 = 项目路径(项目.根目录, 数据.入口);
    if (!exists(项目.入口) || !isFile(项目.入口))
        throw new Exception("找不到项目入口：“" ~ 项目.入口 ~ "”。");

    if (数据.输出.length == 0)
        项目.输出 = 默认输出路径(项目.根目录, 项目.名称);
    else
    {
        项目.输出 = 项目路径(项目.根目录, 数据.输出);
        if (extension(项目.输出).length == 0)
            项目.输出 ~= 可执行后缀();
    }

    项目.测试入口 = 默认测试入口路径(项目.根目录);
    if (数据.测试入口.length > 0)
        项目.测试入口 = 项目路径(项目.根目录, 数据.测试入口);

    项目.模块路径 = 解析路径列表(项目.根目录, 数据.模块路径);
    项目.直接依赖 = 绝对化依赖(项目.根目录, 数据.依赖);
    if (解析依赖)
    {
        foreach (声明; 项目.直接依赖)
            解析一个依赖(项目, 声明, []);
    }

    if (解析依赖 && 校验锁 && exists(项目.锁文件))
    {
        string 错误;
        if (!校验锁文件(项目, 错误))
            throw new Exception(错误);
    }
    return 项目;
}

/// 从指定目录向上查找项目清单。
string 找项目清单(string 起目录 = "")
{
    auto 目录 = 起目录.length > 0
        ? buildNormalizedPath(absolutePath(起目录))
        : buildNormalizedPath(absolutePath(getcwd()));
    for (;;)
    {
        auto 候选 = 项目清单路径(目录);
        if (exists(候选) && isFile(候选))
            return 候选;
        auto 父目录 = dirName(目录);
        if (父目录 == 目录)
            break;
        目录 = 父目录;
    }
    throw new Exception("找不到项目清单“项目.json”。请在项目根目录运行，或用“--清单”指定清单路径。");
}

/// 项目自身模块路径：项目根与清单中的模块路径。
string[] 项目自身模块路径(项目配置 项目)
{
    string[] 路径;
    路径 ~= 项目.根目录;
    路径 ~= 项目.模块路径;
    return 路径;
}

/// 包搜索路径：项目名指项目自身，依赖名指依赖根目录及其模块搜索路径。
string[][string] 项目包搜索路径(项目配置 项目)
{
    string[][string] 包路径;
    if (!项目.名称.canFind("·"))
        包路径[项目.名称] = 项目自身模块路径(项目);
    auto 依赖名 = 项目.依赖表.keys;
    依赖名.sort;
    foreach (名; 依赖名)
    {
        包路径[名] ~= 项目.依赖表[名].根目录;
        包路径[名] ~= 项目.依赖表[名].模块路径;
    }
    return 包路径;
}
