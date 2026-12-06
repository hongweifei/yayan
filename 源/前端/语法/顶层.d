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
import 前端.编译状态;
import 前端.语法.语句;
import 前端.语法.语法树;
import 前端.语法.模块导入 : 模块加载;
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
    mixin 模块加载!();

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
                    语法错误(看().行, 看().列, "英文函数应写成“function 名称（参数）：”。");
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
                语法错误(引词.行, 引词.列, "模块别名不能包含“·”。");
        }
        if (遇标("。") || 遇标("；") || 遇标("？") || 遇标("！"))
            取();
        导入模块路径(名, 别名, 引词);
    }

    private void 加入函数集(节点 f)
    {
        auto 键 = f.函数键.length > 0 ? f.函数键 : f.名;
        if (键 in 函数已纳入)
            return;
        函数已纳入[键] = true;
        函数集 ~= f;
    }
}
