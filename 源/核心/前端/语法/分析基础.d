module 前端.语法.分析基础;

import std.algorithm.searching : canFind;
import std.array : join;
import std.conv : to;
import std.string : split;

// 这些导入供词流、作用域与函数解析的 mixin 在本类作用域展开时解析符号。
import 公共.诊断 : 编译错误, 语法错误;
import 前端.词法.词法单元 : 词, 词类;
import 前端.词法.扫描器 : 词法器;
import 前端.语言.配置 : 语言配置, 语法风格;
import 前端.语言.目录 : 取语言配置;
import 前端.编译状态 : 编译上下文;
import 前端.语义.符号表 : 符号表, 符号种类;
import 前端.语法.词流 : 词流状态;
import 前端.语法.作用域 : 作用域管理;
import 前端.语法.函数解析 : 函数引用解析;
import 语言.内置 : 是内置函数;

/// 语法分析的共享状态。词流、作用域与函数解析分别由独立模块提供。
class 分析基础
{
    protected 词法器 词法;
    protected 语言配置 语言;
    protected 词[] 缓冲;
    protected int[string][] 变量域;
    protected 编译上下文 上下文;
    protected string[] 导入链;
    protected string 文件;
    protected string 命名空间;
    /// 当前模块所属包。单文件编译与标准库模块为空。
    public string 包名;
    /// 当前模块可见的裸函数名到函数键的映射。同名函数可以对应多个键。
    protected string[][string] 可见函数;
    /// 当前模块可见的模块命名空间。导入名与别名只在本模块内有效。
    protected string[string] 可见命名空间;
    protected int 函数深度;
    protected int 循环深度;
    /// 最近一次收句使用的结束符。语句组据此判断分号、逗号之后是否继续。
    protected string 上一结束符;

    this(string 文本, string 文件, 编译上下文 上下文, string[] 导入链,
        string 命名空间 = "", 语言配置 语言 = 语言配置.init)
    {
        auto 配置 = 语言;
        if (配置.名.length == 0)
            配置 = 上下文.语言;
        if (配置.名.length == 0)
            配置 = 取语言配置("中文");
        this.语言 = 配置;
        this.词法 = new 词法器(文本, 配置);
        this.文件 = 文件;
        this.上下文 = 上下文;
        if (this.上下文.符号 is null)
            this.上下文.符号 = new 符号表;
        this.导入链 = 导入链;
        this.命名空间 = 命名空间;
        if (命名空间.length > 0)
        {
            可见命名空间[命名空间] = 命名空间;
            foreach (段; 命名空间.split("·"))
            {
                if (!(段 in 词法.关键字))
                    词法.登记名(段);
            }
        }
    }

    mixin 词流状态!();
    mixin 函数引用解析!();
    mixin 作用域管理!();

    /// 记录未定义名称并保留占位节点，让同一语句中的其他名称继续解析。
    protected void 记录名称错误(int 行, int 列, string 名)
    {
        记录诊断(行, 列, "未定义的名称“" ~ 名 ~ "”。");
    }

    /// 记录名称与声明类诊断，不中断当前语句。
    protected void 记录诊断(int 行, int 列, string 消息)
    {
        上下文.诊断 ~= new 编译错误(行, 列, 消息, "Y3002");
    }
}
