module 前端.语法.顶层;

import std.algorithm.searching : canFind;
import std.array : join;
import std.file : exists, readText;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, dirSeparator;
import std.string : split;

import 基础.诊断;
import 前端.词法.词法单元;
import 前端.语法.编译状态;
import 前端.语法.语句;
import 前端.语法.语法树;

/// 函数参数及其可选类型标注。
private struct 参数声明
{
    string 名;
    string 类型;
}

/// 顶层分析：模块导入、函数定义与顶层语句。
class 顶层分析器 : 语句分析器
{
    public 节点[] 函数集;
    public 节点[] 语句集;

    this(string 文本, string 文件, 编译上下文 上下文, string[] 导入链)
    {
        super(文本, 文件, 上下文, 导入链);
    }

    void 分析()
    {
        入域();
        while (!遇结束())
        {
            if (遇("引"))
            {
                导入模块();
                continue;
            }
            if (遇("设") && 看(1).类 == 词类.关键字 && 看(1).键 == "函数")
            {
                函数集 ~= 分析设函数();
                continue;
            }
            auto 语句 = 分析语句();
            if (语句.类 != 节点类.注释)
                语句集 ~= 语句;
        }
        出域();
    }

    private void 导入模块()
    {
        auto 引词 = 取();
        auto 名 = 词法.读取书名();
        if (遇标("。") || 遇标("；") || 遇标("？") || 遇标("！"))
            取();

        auto 段 = 拆分模块名(名, 引词.行, 引词.列);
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
        if (绝对 in 上下文.已导入)
            return;

        上下文.已导入[绝对] = true;
        string 文本;
        try
            文本 = readText(路径);
        catch (Exception)
            抛错(引词.行, 引词.列, "无法读取模块《" ~ 名 ~ "》。");
        auto 子 = new 顶层分析器(文本, 路径, 上下文, 导入链 ~ 绝对);
        子.分析();
        if (子.语句集.length > 0)
            抛错(引词.行, 引词.列, "模块《" ~ 名 ~ "》只能包含函数定义与引用。");
        函数集 ~= 子.函数集;
        foreach (f; 子.函数集)
        {
            foreach (域; 变量域)
            {
                if (f.名 in 域)
                    抛错(引词.行, 引词.列, "模块《" ~ 名 ~ "》中的函数“" ~ f.名 ~ "”与已声明的变量同名。");
            }
            词法.登记名(f.名);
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

    // 函数

    private 节点 分析设函数()
    {
        auto 头 = 取(); // 设
        期待("函数", "“设”之后应为“函数”。");
        auto 名行 = 看().行;
        auto 名列 = 看().列;
        auto 名 = 取名称(["，"]);
        期待标("，", "函数名之后应有逗号。");

        参数声明[] 参数;
        if (遇("取"))
        {
            取();
            参数 = 读参数表();
        }
        return 分析函数声明(名, 参数, 头, 名行, 名列);
    }

    /// 读取顿号分隔的参数表，并消费参数表后的逗号。
    private 参数声明[] 读参数表()
    {
        参数声明[] 参数;
        参数 ~= 读参数();
        while (遇标("、"))
        {
            取();
            参数 ~= 读参数();
        }
        期待标("，", "参数表之后应有逗号。");
        return 参数;
    }

    /// 读取单个参数及其可选类型标注。
    private 参数声明 读参数()
    {
        参数声明 参数;
        参数.名 = 取名称(["：", "、", "，"]);
        if (有括号类型标注())
            参数.类型 = 读括号类型标注();
        return 参数;
    }

    /// 登记函数、建立参数作用域并读取函数体。
    private 节点 分析函数声明(string 名, 参数声明[] 参数, 词 头, int 名行, int 名列)
    {
        登记函数(名, 名行, 名列, cast(int)参数.length);
        入域();
        foreach (p; 参数)
            声明变量(p.名, 名行, 名列);
        函数深度++;
        auto 体 = 读函数体();
        函数深度--;
        出域();
        return 建函数节点(名, 参数, 体, 头);
    }

    private 节点 建函数节点(string 名, 参数声明[] 参数, 节点 体, 词 头)
    {
        auto f = 节点.造(节点类.函数定义, 头.行, 头.列);
        f.名 = 名;
        foreach (p; 参数)
        {
            f.名表 ~= p.名;
            f.类型表 ~= p.类型;
        }
        if (体.类 == 节点类.语句组)
            f.子 ~= 体;
        else
        {
            auto 组 = 节点.造(节点类.语句组);
            组.子 ~= 体;
            f.子 ~= 组;
        }
        return f;
    }

    private 节点 读函数体()
    {
        if (遇("返回"))
            return 分析返回();
        if (遇("则"))
        {
            取();
            期待标("：", "“则”之后应写冒号。");
            return 分析分支();
        }
        抛错(看().行, 看().列, "函数体应以“返回”或“则：”开始。");
        return 节点.init;
    }
}
