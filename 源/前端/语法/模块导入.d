module 前端.语法.模块导入;

import std.algorithm.searching : canFind;
import std.array : join;
import std.file : exists, readText;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, dirSeparator;
import std.string : split;

import 基础.诊断 : 语法错误, 诊断语言, 设诊断语言;
import 前端.词法.词法单元 : 词;
import 前端.语言.指令 : 解析语言指令;
import 前端.编译状态;
import 前端.语法.语法树 : 节点;

/// 模块路径解析、模块加载和跨模块函数接收。
mixin template 模块加载()
{
    protected void 导入模块路径(string 名, string 别名, 词 引词)
    {
        auto 段 = 拆分模块名(名, 引词.行, 引词.列);
        foreach (ref 段名; 段)
            段名 = 语言.规范模块名(段名);
        string 相对;
        string[] 候选;
        bool 已知包 = false;

        if (段.length > 1)
        {
            auto 包名 = 段[0];
            if (包名 in 上下文.包搜索路径)
            {
                已知包 = true;
                相对 = 模块文件路径(段[1 .. $]);
                foreach (目录; 上下文.包搜索路径[包名])
                    候选 ~= 目录;
            }
        }
        if (!已知包)
        {
            相对 = 模块文件路径(段);
            候选 ~= 文件.dirName;
            候选 ~= 上下文.搜索路径;
        }

        string 路径;
        foreach (目录; 候选)
        {
            auto p = buildPath(目录, 相对);
            if (exists(p))
            {
                路径 = p;
                break;
            }
        }
        if (路径.length == 0)
            语法错误(引词.行, 引词.列, "找不到模块《" ~ 名 ~ "》。");

        auto 绝对 = buildNormalizedPath(absolutePath(路径));
        if (导入链.canFind(绝对))
            语法错误(引词.行, 引词.列, "模块《" ~ 名 ~ "》出现循环引用。");

        auto 规范模块名 = 段.join("·");
        auto 规范名 = 绝对 in 上下文.模块规范名 ? 上下文.模块规范名[绝对] : 规范模块名;
        if (名 in 上下文.命名空间别名)
        {
            auto 已有规范 = 上下文.命名空间别名[名];
            if (已有规范 in 上下文.命名空间来源 && 上下文.命名空间来源[已有规范] != 绝对)
                语法错误(引词.行, 引词.列, "模块名《" ~ 名 ~ "》对应不同的文件。");
        }
        if (别名 in 可见命名空间)
        {
            auto 已有规范 = 可见命名空间[别名];
            if (已有规范 != 规范名)
                语法错误(引词.行, 引词.列, "模块别名“" ~ 别名 ~ "”对应不同的文件。");
        }
        if (规范名 in 上下文.命名空间来源 && 上下文.命名空间来源[规范名] != 绝对)
            语法错误(引词.行, 引词.列, "模块名《" ~ 规范名 ~ "》对应不同的文件。");

        上下文.模块规范名[绝对] = 规范名;
        上下文.命名空间别名[名] = 规范名;
        上下文.命名空间来源[规范名] = 绝对;
        可见命名空间[名] = 规范名;
        可见命名空间[别名] = 规范名;
        可见命名空间[规范名] = 规范名;
        foreach (段名; 段)
            登记命名空间(段名);
        登记命名空间(别名);

        if (绝对 in 上下文.已导入)
        {
            foreach (f; 上下文.模块函数集[绝对])
                接收函数(f, 名, 引词.行, 引词.列);
            return;
        }

        上下文.已导入[绝对] = true;
        string 文本;
        try
            文本 = readText(路径);
        catch (Exception)
            语法错误(引词.行, 引词.列, "无法读取模块《" ~ 名 ~ "》。");
        auto 解析 = 解析语言指令(文本, this.语言);
        auto 子 = new 顶层分析器(解析.文本, 路径, 上下文, 导入链 ~ 绝对, 规范名, 解析.语言);
        auto 旧语言 = 诊断语言();
        设诊断语言(解析.语言.名);
        scope (exit)
            设诊断语言(旧语言);
        子.分析();
        子.规范用户类型();
        if (子.语句集.length > 0)
            语法错误(引词.行, 引词.列, "模块《" ~ 名 ~ "》只能包含记录定义、映射定义、枚举定义、函数定义与引用。");
        上下文.模块函数集[绝对] = 子.函数集.dup;
        foreach (f; 子.函数集)
            接收函数(f, 名, 引词.行, 引词.列);
    }

    private void 接收函数(节点 f, string 模块名, int 行, int 列)
    {
        foreach (域; 变量域)
        {
            if (f.名 in 域)
                语法错误(行, 列, "模块《" ~ 模块名 ~ "》中的函数“" ~ f.名 ~ "”与已声明的变量同名。");
        }
        加入函数集(f);
        加可见函数(f.名, f.函数键);
        if (f.命名空间.length > 0)
        {
            可见命名空间[f.命名空间] = f.命名空间;
            登记命名空间(f.命名空间);
        }
        词法.登记名(f.名);
    }

    /// 把命名空间的各段登记为词法名称，避免关键字前缀拆散较长的段名。
    private void 登记命名空间(string 名)
    {
        foreach (段; 名.split("·"))
        {
            if (!(段 in 词法.关键字))
                词法.登记名(段);
        }
    }

    /// 把书名号中的模块名拆成包名与路径段。间隔号“·”对应目录分隔。
    private string[] 拆分模块名(string 名, int 行, int 列)
    {
        auto 段 = 名.split("·");
        foreach (段名; 段)
        {
            if (段名.length == 0)
                语法错误(行, 列, "模块名《" ~ 名 ~ "》中“·”两侧应写名称。");
            if (段名 == "." || 段名 == ".." || 段名.canFind('/') || 段名.canFind('\\'))
                语法错误(行, 列, "模块名《" ~ 名 ~ "》含有非法路径片段“" ~ 段名 ~ "”。");
        }
        return 段;
    }

    private string 模块文件路径(string[] 段)
    {
        return 段.join(dirSeparator) ~ ".雅";
    }
}
