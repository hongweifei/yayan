module 前端.分析;

import std.file : readText;
import std.path : absolutePath, buildNormalizedPath;

import 基础.诊断 : 编译错误, 诊断集合, 设诊断语言, 设诊断文件;
import 前端.编译状态;
import 前端.类型.检查;
import 前端.语法.顶层;
import 前端.语法.语法树;
import 前端.语义.符号表 : 符号表;
import 前端.语言.指令 : 解析语言指令;
import 前端.语言.目录 : 取语言配置;

/// 从文件路径分析出语法树，自动处理“引”入的模块。
/// 执行类型检查为 false 时只做语法分析，供语法树查看命令使用。
/// 包搜索路径与包规则由项目构建提供；单文件编译留空，按目录路径解析“·”模块名。
/// 起始包名标识本次分析的根模块所属包；单文件编译留空。
节点 分析源文件(string 路径, string[] 搜索路径, bool 执行类型检查 = true,
    string[][string] 包搜索路径 = null, string 语言 = "中文",
    string[string]* 文件语言 = null, 包规则[string] 包规则表 = null,
    string 起始包名 = "", string 起始命名空间 = "")
{
    auto 上下文 = new 编译上下文;
    上下文.符号 = new 符号表;
    auto 默认语言 = 取语言配置(语言);
    上下文.语言 = 默认语言;
    上下文.搜索路径 = 搜索路径;
    上下文.包搜索路径 = 包搜索路径;
    上下文.包规则表 = 包规则表;
    auto 绝对 = buildNormalizedPath(absolutePath(路径));
    设诊断文件(绝对);
    上下文.已导入[绝对] = true;
    if (起始包名.length > 0)
        上下文.文件包名[绝对] = 起始包名;

    try
    {
        string 文本;
        try
            文本 = readText(路径);
        catch (Exception)
            throw new 编译错误(0, 0, "无法读取源文件“" ~ 路径 ~ "”。请确认文件存在，且以 UTF-8 编码保存。", "Y5001");

        auto 解析 = 解析语言指令(文本, 默认语言);
        上下文.语言 = 解析.语言;
        上下文.文件语言[绝对] = 解析.语言.名;
        设诊断语言(解析.语言.名);
        auto 分析器 = new 顶层分析器(解析.文本, 路径, 上下文, [绝对], 起始命名空间, 解析.语言);
        分析器.包名 = 起始包名;
        分析器.分析();
        分析器.规范用户类型();
        上下文.模块函数集[绝对] = 分析器.函数集.dup;

        auto 程序 = 节点.造(节点类.程序);
        程序.子 = 分析器.记录集 ~ 分析器.映射集 ~ 分析器.枚举集 ~ 分析器.细化集 ~
        分析器.函数集 ~ 分析器.语句集;
        if (执行类型检查 && !上下文.有语法错误)
            检查类型(程序, 上下文.符号, 上下文);
        if (文件语言 !is null)
            *文件语言 = 上下文.文件语言;
        if (上下文.诊断.length > 0)
            throw new 诊断集合(上下文.诊断);
        return 程序;
    }
    catch (Exception e)
    {
        if (文件语言 !is null)
            *文件语言 = 上下文.文件语言;
        throw e;
    }
}
