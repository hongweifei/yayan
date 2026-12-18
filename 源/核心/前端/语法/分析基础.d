module 前端.语法.分析基础;

import std.algorithm.searching : canFind;
import std.array : join;
import std.conv : to;
import std.string : split;
import std.algorithm.searching : canFind;

// 这些导入供词流、作用域与函数解析的 mixin 在本类作用域展开时解析符号。
import 公共.诊断 : 编译错误, 语法错误;
import 前端.词法.词法单元 : 词, 词类;
import 前端.词法.扫描器 : 词法器;
import 前端.语言.配置 : 语言配置, 语法风格;
import 前端.语言.目录 : 取语言配置;
import 前端.编译状态 : 编译上下文;
import 前端.语义.符号表 : 符号表, 符号种类, 记录定义, 映射定义, 枚举定义, 细化定义;
import 前端.语法.词流 : 词流状态;
import 前端.语法.作用域 : 作用域管理;
import 前端.语法.函数解析 : 函数引用解析;
import 语言.内置 : 是内置函数;
import 语言.类型 : 是表类型, 表类型, 表元素类型, 带元素表类型, 记录类型, 映射类型, 枚举类型;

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

    /// 判断导入模块中的名称是否已在“本模块公开”中列出。
    protected bool 名称公开(string 规范命名空间, string 名)
    {
        if (规范命名空间 == 命名空间)
            return true;
        auto 列表 = 规范命名空间 in 上下文.模块公开名称;
        return 列表 !is null && (*列表).canFind(名);
    }

    /// 查找导入模块中唯一公开的用户类型短名；不包含当前模块的本地类型。
    protected string 查找可见类型键(string 名, int 行 = 0, int 列 = 0)
    {
        if (名.length == 0 || 名.canFind("·"))
            return "";
        string 候选;
        int 数量;
        bool[string] 已看;
        foreach (源, 规范; 可见命名空间)
        {
            if (规范 == 命名空间 || 规范 in 已看)
                continue;
            已看[规范] = true;
            if (!名称公开(规范, 名))
                continue;
            auto 键 = 规范.length > 0 ? 规范 ~ "·" ~ 名 : 名;
            记录定义 记录;
            映射定义 映射;
            枚举定义 枚举;
            细化定义 细化;
            if (上下文.符号.取记录(键, 记录) ||
                上下文.符号.取映射(键, 映射) ||
                上下文.符号.取枚举(键, 枚举) ||
                上下文.符号.取细化(键, 细化))
            {
                候选 = 键;
                ++数量;
            }
        }
        if (数量 == 1)
            return 候选;
        if (数量 > 1)
            语法错误(行, 列, "类型“" ~ 名 ~ "”在多个模块中可见，请写完整限定名。", "Y3001");
        return "";
    }

    /// 解析当前语法位置可见的记录、映射、枚举或细化类型完整键。
    /// 未知的未限定类型保留原文，交由类型检查阶段报告。
    protected string 解析类型名键(string 类型, int 行 = 0, int 列 = 0)
    {
        if (类型.length == 0 || 类型 == 记录类型 || 类型 == 映射类型 ||
            类型 == 枚举类型 || (类型.length > "记录{".length &&
            类型[0 .. "记录{".length] == "记录{"))
            return 类型;
        记录定义 记录;
        映射定义 映射;
        枚举定义 枚举;
        细化定义 细化;
        if (!类型.canFind("·") && (上下文.符号.取记录(类型, 记录) ||
            上下文.符号.取映射(类型, 映射) ||
            上下文.符号.取枚举(类型, 枚举) ||
            上下文.符号.取细化(类型, 细化)))
            return 类型;
        if (是表类型(类型))
        {
            if (类型 == 表类型)
                return 类型;
            auto 元素 = 表元素类型(类型);
            auto 规范元素 = 解析类型名键(元素, 行, 列);
            return 规范元素 == 元素 ? 类型 : 带元素表类型(规范元素);
        }
        if (类型.canFind("·"))
        {
            auto 段 = 类型.split("·");
            auto 末段 = 段[$ - 1];
            auto 源前缀 = 段[0 .. $ - 1].join("·");
            string 规范前缀;
            if (源前缀 in 可见命名空间)
                规范前缀 = 可见命名空间[源前缀];
            else
            {
                string[] 规范段;
                foreach (段名; 段[0 .. $ - 1])
                    规范段 ~= 语言.规范模块名(段名);
                auto 规范名 = 规范段.join("·");
                if (规范名 in 可见命名空间)
                    规范前缀 = 可见命名空间[规范名];
            }
            if (规范前缀.length > 0 && 名称公开(规范前缀, 末段))
            {
                auto 键 = 规范前缀 ~ "·" ~ 末段;
                if (上下文.符号.取记录(键, 记录) ||
                    上下文.符号.取映射(键, 映射) ||
                    上下文.符号.取枚举(键, 枚举) ||
                    上下文.符号.取细化(键, 细化))
                    return 键;
            }
            if (行 > 0 || 列 > 0)
                语法错误(行, 列, "未知类型“" ~ 类型 ~ "”。", "Y3001");
            return "";
        }
        auto 本地 = 命名空间.length > 0 ? 命名空间 ~ "·" ~ 类型 : 类型;
        if (上下文.符号.取记录(本地, 记录) ||
            上下文.符号.取映射(本地, 映射) ||
            上下文.符号.取枚举(本地, 枚举) ||
            上下文.符号.取细化(本地, 细化))
            return 本地;
        auto 可见键 = 查找可见类型键(类型, 行, 列);
        return 可见键.length > 0 ? 可见键 : 类型;
    }

    /// 解析变量或常量名称，支持模块限定名和导入模块的公开裸名。
    protected int 解析变量名称(string 名, out string 完整键, bool 记录 = true,
        int 行 = 0, int 列 = 0)
    {
        完整键 = "";
        auto 本地 = 查变量符号(名);
        if (本地 != 0)
            return 本地;
        if (名.canFind("·"))
        {
            auto 段 = 名.split("·");
            auto 末段 = 段[$ - 1];
            auto 源前缀 = 段[0 .. $ - 1].join("·");
            string 规范前缀;
            if (源前缀 in 可见命名空间)
                规范前缀 = 可见命名空间[源前缀];
            else
            {
                string[] 规范段;
                foreach (s; 段[0 .. $ - 1])
                    规范段 ~= 语言.规范模块名(s);
                auto 译前缀 = 规范段.join("·");
                if (译前缀 in 可见命名空间)
                    规范前缀 = 译前缀;
            }
            if (规范前缀.length == 0 || !名称公开(规范前缀, 末段))
            {
                if (记录)
                    记录诊断(行, 列, "没有可见的变量或常量“" ~ 名 ~ "”。");
                return 0;
            }
            完整键 = 规范前缀 ~ "·" ~ 末段;
            auto 符号编号 = 上下文.符号.按完整键查变量(完整键);
            if (符号编号 == 0 && 记录)
                记录诊断(行, 列, "没有可见的变量或常量“" ~ 名 ~ "”。");
            return 符号编号;
        }
        // 模块内函数可以引用本模块稍后或其他位置的顶层状态与常量。
        auto 本模块键 = 本地函数键(名);
        auto 本模块符号 = 上下文.符号.按完整键查变量(本模块键);
        if (本模块符号 != 0)
        {
            完整键 = 本模块键;
            return 本模块符号;
        }
        int 候选;
        int 数量;
        bool[string] 已看;
        foreach (源, 规范; 可见命名空间)
        {
            if (规范 == 命名空间 || 规范 in 已看)
                continue;
            已看[规范] = true;
            if (!名称公开(规范, 名))
                continue;
            auto 键 = 规范.length > 0 ? 规范 ~ "·" ~ 名 : 名;
            auto 编号 = 上下文.符号.按完整键查变量(键);
            if (编号 != 0)
            {
                候选 = 编号;
                完整键 = 键;
                ++数量;
            }
        }
        if (数量 == 1)
            return 候选;
        if (数量 > 1)
        {
            if (记录)
                记录诊断(行, 列, "变量或常量“" ~ 名 ~ "”在多个模块中可见，请写完整限定名。");
            return 0;
        }
        if (记录)
            记录诊断(行, 列, "未定义的名称“" ~ 名 ~ "”。");
        return 0;
    }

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
