module 前端.语法.顶层;

import std.algorithm.searching : canFind;
import std.array : join;
import std.file : exists, readText;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, dirSeparator;
import std.string : split;

import 基础.诊断;
import 前端.词法.词法单元;
import 前端.语言.配置 : 语法风格, 语言配置;
import 前端.语言.指令 : 解析语言指令;
import 前端.语法.参数 : 参数声明; // 方言顶层 mixin 的函数签名使用。
import 前端.语法.编译状态;
import 前端.语法.语句;
import 前端.语法.语法树;
import 前端.语法.方言.中文顶层;
import 前端.语法.方言.英文顶层;
import 前端.语法.方言.日文顶层;

/// 顶层分析：模块导入、函数定义与顶层语句。
class 顶层分析器 : 语句分析器
{
    public 节点[] 函数集;
    public 节点[] 语句集;
    private bool[string] 函数已纳入;

    this(string 文本, string 文件, 编译上下文 上下文, string[] 导入链,
        string 命名空间 = "", 语言配置 语言 = 语言配置.init)
    {
        super(文本, 文件, 上下文, 导入链, 命名空间, 语言);
    }

    mixin 中文顶层!();
    mixin 英文顶层!();
    mixin 日文顶层!();

    void 分析()
    {
        入域();
        while (!遇结束())
        {
            跳过连接词();
            if (遇结束())
                break;
            if (分析方言顶层())
                continue;
            if (遇("引"))
            {
                导入模块();
                continue;
            }
            if (遇("设") && 看(1).类 == 词类.关键字 && 看(1).键 == "函数")
            {
                加入函数集(分析设函数());
                continue;
            }
            auto 语句 = 分析语句();
            if (语句.类 != 节点类.注释)
                语句集 ~= 语句;
        }
        出域();
    }

    /// 方言顶层入口：英文函数、日文函数与日文后置导入。
    /// 中文与伪中国语继续走规范中文的“引”和“设函数”。
    protected bool 分析方言顶层()
    {
        final switch (语言.语法)
        {
            case 语法风格.中文:
                return false;
            case 语法风格.英文:
                if (遇("设") && 看(1).类 == 词类.关键字 && 看(1).键 == "函数")
                    抛错(看().行, 看().列, "英文函数应写成“function 名称（参数）：”。");
                if (遇("函数"))
                {
                    加入函数集(分析英文函数());
                    return true;
                }
                return false;
            case 语法风格.日文:
                if (遇("関数"))
                {
                    加入函数集(分析日文函数());
                    return true;
                }
                if (看().类 == 词类.标点 && 看().文 == "《")
                {
                    日文导入();
                    return true;
                }
                return false;
            case 语法风格.伪中国语:
                return false;
        }
    }

    private void 导入模块()
    {
        auto 引词 = 取();
        auto 名 = 词法.读取书名();
        string 别名 = 名;
        if (遇("为"))
        {
            取();
            别名 = 词法.读取名称([]);
            if (别名.canFind("·"))
                抛错(引词.行, 引词.列, "模块别名不能包含“·”。");
        }
        if (遇标("。") || 遇标("；") || 遇标("？") || 遇标("！"))
            取();
        导入模块路径(名, 别名, 引词);
    }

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
            抛错(引词.行, 引词.列, "找不到模块《" ~ 名 ~ "》。");

        auto 绝对 = buildNormalizedPath(absolutePath(路径));
        if (导入链.canFind(绝对))
            抛错(引词.行, 引词.列, "模块《" ~ 名 ~ "》出现循环引用。");

        auto 规范模块名 = 段.join("·");
        auto 规范名 = 绝对 in 上下文.模块规范名 ? 上下文.模块规范名[绝对] : 规范模块名;
        if (名 in 上下文.命名空间别名)
        {
            auto 已有规范 = 上下文.命名空间别名[名];
            if (已有规范 in 上下文.命名空间来源 && 上下文.命名空间来源[已有规范] != 绝对)
                抛错(引词.行, 引词.列, "模块名《" ~ 名 ~ "》对应不同的文件。");
        }
        if (别名 in 可见命名空间)
        {
            auto 已有规范 = 可见命名空间[别名];
            if (已有规范 != 规范名)
                抛错(引词.行, 引词.列, "模块别名“" ~ 别名 ~ "”对应不同的文件。");
        }
        if (规范名 in 上下文.命名空间来源 && 上下文.命名空间来源[规范名] != 绝对)
            抛错(引词.行, 引词.列, "模块名《" ~ 规范名 ~ "》对应不同的文件。");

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
            抛错(引词.行, 引词.列, "无法读取模块《" ~ 名 ~ "》。");
        auto 解析 = 解析语言指令(文本, this.语言);
        auto 子 = new 顶层分析器(解析.文本, 路径, 上下文, 导入链 ~ 绝对, 规范名, 解析.语言);
        auto 旧语言 = 诊断语言();
        设诊断语言(解析.语言.名);
        scope (exit)
            设诊断语言(旧语言);
        子.分析();
        if (子.语句集.length > 0)
            抛错(引词.行, 引词.列, "模块《" ~ 名 ~ "》只能包含函数定义与引用。");
        上下文.模块函数集[绝对] = 子.函数集.dup;
        foreach (f; 子.函数集)
            接收函数(f, 名, 引词.行, 引词.列);
    }

    private void 接收函数(节点 f, string 模块名, int 行, int 列)
    {
        foreach (域; 变量域)
        {
            if (f.名 in 域)
                抛错(行, 列, "模块《" ~ 模块名 ~ "》中的函数“" ~ f.名 ~ "”与已声明的变量同名。");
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

    private void 加入函数集(节点 f)
    {
        auto 键 = f.函数键.length > 0 ? f.函数键 : f.名;
        if (键 in 函数已纳入)
            return;
        函数已纳入[键] = true;
        函数集 ~= f;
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
                抛错(行, 列, "模块名《" ~ 名 ~ "》中“·”两侧应写名称。");
            if (段名 == "." || 段名 == ".." || 段名.canFind('/') || 段名.canFind('\\'))
                抛错(行, 列, "模块名《" ~ 名 ~ "》含有非法路径片段“" ~ 段名 ~ "”。");
        }
        return 段;
    }

    private string 模块文件路径(string[] 段)
    {
        return 段.join(dirSeparator) ~ ".雅";
    }
}
