module 前端.语言.指令;

import std.algorithm.searching : startsWith;
import std.conv : to;
import std.string : strip;

import 前端.语言.配置;
import 前端.语言.目录 : 取语言配置;

/// 一个源文件的文本与最终生效的语言配置。
struct 源文本
{
    string 文本;
    语言配置 语言;
}

/// 读取源文件第一行的语言指令。没有指令时沿用调用方给出的默认语言。
/// 指令行会被替换为等长空格，保留后续源码的行号。
/// 支持“#语言 中文”与“#language english”两种写法；前缀后必须至少有一个空白。
源文本 解析语言指令(string 文本, 语言配置 默认语言)
{
    if (文本.length >= 3 && 文本[0 .. 3] == "\uFEFF")
        文本 = 文本[3 .. $];

    size_t 换行 = 0;
    while (换行 < 文本.length && 文本[换行] != '\n' && 文本[换行] != '\r')
        换行++;

    auto 首行 = 文本[0 .. 换行];
    string 声明;
    bool 见指令;
    foreach (前缀; ["#语言", "#language"])
    {
        if (首行.startsWith(前缀))
        {
            auto 余 = 首行[前缀.length .. $];
            if (余.length == 0)
                throw new Exception("语言指令之后应写语言名称。");
            if (余[0] != ' ' && 余[0] != '\t')
                throw new Exception("语言指令之后应写空格与语言名称。");
            声明 = 余.strip;
            见指令 = true;
            break;
        }
    }

    if (!见指令)
        return 源文本(文本, 默认语言);
    if (声明.length == 0)
        throw new Exception("语言指令之后应写语言名称。");

    auto 配置 = 取语言配置(声明);
    auto 空白 = new char[首行.length];
    空白[] = ' ';
    auto 剩余 = 文本[换行 .. $];
    return 源文本(to!string(空白) ~ 剩余, 配置);
}
