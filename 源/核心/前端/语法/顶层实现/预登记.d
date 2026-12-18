module 前端.语法.顶层实现.预登记;

import std.algorithm.searching : canFind;
import std.array : join;
import std.conv : to;
import std.file : exists, isDir, readText;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, dirSeparator;
import std.string : indexOf, split, strip;

import 公共.诊断;
import 前端.词法.词法单元;
import 前端.语言.配置 : 语法风格, 语言配置;
import 前端.语言.指令 : 解析语言指令;
import 前端.包边界 : 包归属;
import 前端.语法.参数 : 参数声明; // 方言顶层 mixin 的函数签名使用。
import 前端.编译状态;
import 前端.语法.语句;
import 语言.语法树;
import 前端.语法.模块导入 : 模块加载;
import 前端.语义.符号表 : 记录定义, 映射定义, 枚举定义, 细化定义;
import 语言.类型 : 是类型名, 是表类型, 表类型, 表元素类型, 带元素表类型, 记录类型, 映射类型, 枚举类型, 空类型, 真伪类型;
import 前端.语法.方言.中文顶层;
import 前端.语法.方言.英文顶层;
import 前端.语法.方言.日文顶层;
import 前端.语法.方言.顶层类型;

mixin template 预登记()
{
    /// 分析前先按原文登记函数名与参数个数，函数之间可以相互调用。
    /// 正式定义解析时复用这些签名，不再重复登记。
    private void 预登记函数签名()
    {
        import std.regex : matchAll, regex;

        final switch (语言.语法)
        {
            case 语法风格.中文:
                auto 函数头 = regex(r"^[ \t]*([^\s，。、：（）“”‘’`]+?)函数(接受|返回|如下|可能失败)", "m");
                foreach (m; 源文本.matchAll(函数头))
                {
                    auto 参数个数 = m.captures[2] == "接受" ? 读参数个数(m.post) : 0;
                    预登记(m.captures[1], 参数个数, 位置行(m.pre), 位置列(m.pre));
                }
                auto 外部头 = regex(r"^[ \t]*([^\s，。、：（）“”‘’`]+?)由外部提供", "m");
                foreach (m; 源文本.matchAll(外部头))
                    预登记(m.captures[1], 读外部参数个数(m.post), 位置行(m.pre), 位置列(m.pre));
                break;
            case 语法风格.英文:
                auto 英文头 = regex(r"^[ \t]*function[ \t]+([A-Za-z_][A-Za-z0-9_]*)[ \t]*[（(]", "m");
                foreach (m; 源文本.matchAll(英文头))
                    预登记(m.captures[1], 读括号参数个数(m.post), 位置行(m.pre), 位置列(m.pre));
                break;
            case 语法风格.日文:
                auto 日文头 = regex(r"^[ \t]*関数[ \t]*([^\s（(]+)[ \t]*[（(]", "m");
                foreach (m; 源文本.matchAll(日文头))
                    预登记(m.captures[1], 读括号参数个数(m.post), 位置行(m.pre), 位置列(m.pre));
                break;
        }
    }

    /// 读括号里的参数个数。英文与日文的参数表用逗号或顿号分隔。
    private int 读括号参数个数(string 之后)
    {
        auto 段 = 之后;
        foreach (i, dchar c; 段)
        {
            if (c == '）' || c == ')' || c == '\n' || c == '\r')
            {
                段 = 段[0 .. i];
                break;
            }
        }
        if (段.strip.length == 0)
            return 0;
        int 个数 = 1;
        foreach (dchar c; 段)
        {
            if (c == '，' || c == ',')
                ++个数;
        }
        return 个数;
    }

    /// 从“接受”之后的原文数参数个数。参数之间用顿号分隔，遇冒号或逗号结束。
    private int 读参数个数(string 之后)
    {
        auto 段 = 之后;
        foreach (i, dchar c; 段)
        {
            if (c == '：' || c == '，' || c == '。' || c == '\n' || c == '\r')
            {
                段 = 段[0 .. i];
                break;
            }
        }
        if (段.strip.length == 0)
            return 0;
        int 个数 = 1;
        foreach (dchar c; 段)
        {
            if (c == '、')
                ++个数;
        }
        return 个数;
    }

    /// 外部函数的参数表写在“由外部提供”之后的“接受”之后。
    private int 读外部参数个数(string 之后)
    {
        auto 行尾 = 之后;
        foreach (i, c; 行尾)
        {
            if (c == '\n' || c == '\r')
            {
                行尾 = 行尾[0 .. i];
                break;
            }
        }
        auto 位置 = 行尾.indexOf("接受");
        if (位置 < 0)
            return 0;
        return 读参数个数(行尾[位置 + "接受".length .. $]);
    }

    private int 位置行(string 之前)
    {
        int 行 = 1;
        foreach (c; 之前)
        {
            if (c == '\n')
                ++行;
        }
        return 行;
    }

    private int 位置列(string 之前)
    {
        int 列 = 1;
        foreach (c; 之前)
        {
            if (c == '\n')
                列 = 1;
            else
                ++列;
        }
        return 列;
    }

    private void 预登记(string 名, int 参数个数, int 行, int 列)
    {
        if (名.length == 0 || (命名空间.length == 0 && 是内置函数名(名)))
            return;
        auto 键 = 本地函数键(名);
        if (上下文.符号.预登记函数(名, 键, 参数个数, 行, 列) > 0)
        {
            加可见函数(名, 键);
            词法.登记名(名);
        }
    }
}
