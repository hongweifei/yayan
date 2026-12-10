module 后端.C.生成基础;

import std.array : appender, Appender;
import std.conv : to;

import 后端.C.字面量 : C行文件名;
import 前端.语法.语法树;

/// 一层循环的清理边界：体标记在每轮循环入口建立，循环标记只在计数循环和遍历循环中存在。
struct 循环上下文
{
    string 体标记;
    string 循环标记;
    bool 有循环标记;
}

/// 一条外部函数声明在 C 后端中的签名。
struct 外部函数签名
{
    string 符号;
    string 返回类型;
    string[] 参数类型;
}

/// C 代码生成的共享状态：名称分配、作用域、临时变量、清理标记与缩进。
class C生成基础
{
    protected string[string] 函数名;
    protected 外部函数签名[string] 外部函数表;
    protected string[string] 全局变量;
    protected int 函数号;
    protected int 变量号;
    protected int 临时号;
    protected int 标记号;
    protected int 返回值号;
    protected string[string][] 作用域;
    protected string[] 标记栈;
    protected 循环上下文[] 循环栈;
    protected string 根标记;
    /// 当前生成函数的函数键、参数 C 名与自尾调用的重入标签。
    protected string 当前函数键;
    protected string[] 当前参数名;
    protected string 尾重入标签;
    protected int 缩进层;
    /// 调试构建时在语句前写入 #line，让 C 工具链与调试器回到雅言源位置。
    protected bool 行映射;

    /// 函数在编译器内部的完整标识。内置函数没有函数键，沿用裸名。
    protected string 函数标识(const ref 节点 n)
    {
        return n.函数键.length > 0 ? n.函数键 : n.名;
    }

    /// 登记函数与全局变量，建立 C 标识符映射。
    protected void 登记程序(const ref 节点 程序)
    {
        函数名 = null;
        外部函数表 = null;
        全局变量 = null;
        函数号 = 0;
        int 全局号 = 0;

        foreach (n; 程序.子)
        {
            if (n.类 == 节点类.函数定义)
            {
                auto 键 = 函数标识(n);
                if (n.外部)
                {
                    auto 符号名 = n.外部名.length > 0 ? n.外部名 : n.名;
                    if (键 in 函数名 || 键 in 外部函数表)
                        throw new Exception("函数“" ~ 键 ~ "”重复定义。");
                    if (!是C标识符(符号名))
                        throw new Exception("外部函数“" ~ 键 ~ "”的 C 符号名“" ~
                            符号名 ~ "”不是合法的 C 标识符，请用“外部名”指定。");
                    外部函数表[键] = 外部函数签名(符号名, n.类型, n.类型表.dup);
                    continue;
                }
                if (键 in 函数名 || 键 in 外部函数表)
                    throw new Exception("函数“" ~ 键 ~ "”重复定义。");
                函数名[键] = "f" ~ to!string(++函数号);
            }
            else if (n.类 == 节点类.声明)
            {
                全局变量[n.名] = "g" ~ to!string(++全局号);
            }
        }
    }

    private bool 是C标识符(string 名)
    {
        if (名.length == 0)
            return false;
        foreach (i, 字符; 名)
        {
            bool 字母 = (字符 >= 'a' && 字符 <= 'z') ||
                (字符 >= 'A' && 字符 <= 'Z') || 字符 == '_';
            bool 数字 = 字符 >= '0' && 字符 <= '9';
            if (i == 0 ? !字母 : !(字母 || 数字))
                return false;
        }
        return true;
    }

    /// 外部函数的标量类型映射为固定宽度的 C 类型。
    protected string 外部C类型(string 类型)
    {
        switch (类型)
        {
            case "空": return "void";
            case "数值": return "double";
            case "整数": return "int32_t";
            case "长整数": return "int64_t";
            case "地址": return "uint64_t";
            case "字节": return "uint8_t";
            case "真伪": return "int";
            default:
                throw new Exception("外部函数不支持类型“" ~ 类型 ~ "”。");
        }
    }

    /// 生成 C 函数的参数表。带名形式用于定义，匿名形式用于前置声明。
    protected string 函数签名(const string[] 参数, bool 带名 = false)
    {
        auto 签名 = appender!string;
        if (参数.length == 0)
        {
            签名.put("void");
            return 签名.data;
        }
        foreach (i, p; 参数)
        {
            if (i)
                签名.put(", ");
            签名.put(带名 ? "yy_value " ~ p : "yy_value");
        }
        return 签名.data;
    }

    /// 每个函数或主程序生成前重置局部状态。
    protected void 重设函数状态()
    {
        作用域 = null;
        变量号 = 0;
        临时号 = 0;
        标记号 = 0;
        返回值号 = 0;
        标记栈 = null;
        循环栈 = null;
        根标记 = null;
        当前函数键 = null;
        当前参数名 = null;
        尾重入标签 = null;
        缩进层 = 0;
    }

    protected void 入域()
    {
        string[string] 域;
        作用域 ~= 域;
    }

    protected void 出域()
    {
        作用域 = 作用域[0 .. $ - 1];
    }

    protected string 新变量(string 名)
    {
        auto c = "v" ~ to!string(++变量号);
        作用域[$ - 1][名] = c;
        return c;
    }

    protected string 查变量(string 名)
    {
        foreach_reverse (域; 作用域)
        {
            if (名 in 域)
                return 域[名];
        }
        if (名 in 全局变量)
            return 全局变量[名];
        throw new Exception("内部错误：未找到变量“" ~ 名 ~ "”。");
    }

    protected string 新临时()
    {
        return "t" ~ to!string(++临时号);
    }

    protected string 新标记()
    {
        return "m" ~ to!string(++标记号);
    }

    protected string 新返回值()
    {
        return "r" ~ to!string(++返回值号);
    }

    protected void 发射(ref Appender!string b, string 行)
    {
        foreach (i; 0 .. 缩进层)
            b.put("    ");
        b.put(行);
        b.put("\n");
    }

    /// 调试构建才写行映射；普通构建保持生成的 C 代码简洁。
    protected void 发射行映射(ref Appender!string b, ref 节点 n)
    {
        if (!行映射 || n.行 <= 0 || n.文件.length == 0)
            return;
        发射(b, "#line " ~ to!string(n.行) ~ " " ~ C行文件名(n.文件));
    }
}
