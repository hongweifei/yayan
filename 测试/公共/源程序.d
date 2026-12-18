module 测试.公共.源程序;

import std.algorithm : canFind;
import std.array : join, split;
import std.file : exists, mkdirRecurse, write;
import std.path : buildPath, dirName;
import std.string : replace;

import 测试.公共.断言 : 断言;
import 测试.公共.运行环境 : 结果, 临时, 项目根, 雅言, 后缀, 执行, 运行程序, 行, 文本;

string 写源(string 名, string 内容, bool 带BOM = false)
{
    const 路径 = buildPath(临时, 名 ~ ".雅");
    write(路径, (带BOM ? "\uFEFF" : "") ~ 内容);
    return 路径;
}

void 写文本(string 路径, string 内容)
{
    const 目录 = 路径.dirName;
    if (!目录.exists)
    {
        mkdirRecurse(目录);
    }
    write(路径, 内容);
}

结果 编译源(string 名, string 内容, bool 带BOM = false, string 语言 = "中文")
{
    const 源 = 写源(名, 内容, 带BOM);
    const 可执行 = buildPath(临时, 名 ~ 后缀);
    auto 参数 = ["编译", 源, "-o", 可执行, "--调试"];
    if (语言 != "中文")
    {
        参数 ~= ["--语言", 语言];
    }
    auto 值 = 执行([雅言] ~ 参数);
    值.源 = 源;
    值.可执行 = 可执行;
    return 值;
}
/// 在当前套件临时目录写入一个模块源文件，返回其路径。
string 写模块(string 名, string 内容)
{
    const 路径 = buildPath(临时, 名 ~ ".雅");
    写文本(路径, 内容);
    return 路径;
}

/// 写入多个模块源文件后编译主程序，供模块与包级用例共用。
结果 编译带模块(string 名, string 主内容, string[string] 模块)
{
    foreach (模块名, 内容; 模块)
        写模块(模块名, 内容);
    return 编译源(名, 主内容);
}

结果 运行示例(string 名)
{
    const 可执行 = buildPath(项目根, "构建", "测试", 名 ~ 后缀);
    const 源 = buildPath(项目根, "示例", 名 ~ ".雅");
    const 编译 = 执行([雅言, "编译", 源, "-o", 可执行, "--调试"]);
    if (编译.码 != 0)
    {
        return 结果(编译.码, 编译.输出, false, 源, 可执行);
    }
    const 运行 = 运行程序(可执行);
    return 结果(运行.码, 运行.输出, true, 源, 可执行);
}

结果 运行用例(string 名)
{
    const 可执行 = buildPath(项目根, "构建", "测试", "用例_" ~ 名 ~ 后缀);
    const 源 = buildPath(项目根, "测试", "用例", 名 ~ ".雅");
    const 编译 = 执行([雅言, "编译", 源, "-o", 可执行, "--调试"]);
    if (编译.码 != 0)
    {
        return 结果(编译.码, 编译.输出, false, 源, 可执行);
    }
    const 运行 = 运行程序(可执行);
    return 结果(运行.码, 运行.输出, true, 源, 可执行);
}

void 验证输出(string 名, string 源码, string 期望, string 说明, string 语言 = "中文")
{
    auto 编译 = 编译源(名, 源码, false, 语言);
    auto 运行 = 运行程序(编译.可执行);
    断言(编译.码 == 0 && 运行.码 == 0 && 文本(运行) == 期望, 说明);
}

void 验证逗号输出(string 名, string 源码, string 期望, string 说明, string 语言 = "中文")
{
    auto 编译 = 编译源(名, 源码, false, 语言);
    auto 运行 = 运行程序(编译.可执行);
    断言(编译.码 == 0 && 运行.码 == 0 && 行(运行).join(",") == 期望, 说明);
}

void 验证语言输出(string 名, string 源码, string 语言, string 期望, string 说明)
{
    验证逗号输出(名, 源码, 期望, 说明, 语言);
}

void 验证错误(string 名, string 源码, string 片段, string 说明, string 语言 = "中文")
{
    验证错误(名, 源码, [片段], 说明, 语言);
}

void 验证错误(string 名, string 源码, string[] 片段, string 说明, string 语言 = "中文")
{
    auto 编译 = 编译源(名, 源码, false, 语言);
    bool 符合 = 编译.码 == 1;
    foreach (片段文本; 片段)
    {
        符合 = 符合 && 编译.输出.canFind(片段文本);
    }
    断言(符合, 说明);
}

size_t 出现次数(string 源文本, string 子)
{
    return 源文本.split(子).length - 1;
}

string 无换行(string 源文本)
{
    return 源文本.replace("\r", "").replace("\n", "");
}
