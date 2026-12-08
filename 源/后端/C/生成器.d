module 后端.C.生成器;

import std.array : appender;
import std.conv : to;

import 后端.C.生成基础;
import 后端.C.语句生成;
import 后端.C.字面量 : C字符串;
import 前端.语法.语法树;

/// 把归一后的语法树生成为 C 语言源码。运行库源码由调用方提供并置于文件开头。
class C生成器 : C语句生成器
{
    this(bool 行映射 = false)
    {
        this.行映射 = 行映射;
    }

    string 生成(ref 节点 程序, string 运行库源)
    {
        登记程序(程序);

        auto 结果 = appender!string;
        结果.put(运行库源);
        结果.put("\n\n/* 以下为雅言编译器生成的程序 */\n\n");

        foreach (n; 程序.子)
        {
            if (n.类 != 节点类.函数定义 || n.外部)
                continue;
            结果.put("static yy_value " ~ 函数名[函数标识(n)] ~ "(" ~ 函数签名(n.名表) ~ ");\n");
        }
        结果.put("\n");

        foreach (n; 程序.子)
        {
            if (n.类 != 节点类.函数定义 || !n.外部)
                continue;
            auto 签名 = 外部函数表[函数标识(n)];
            结果.put("extern " ~ 外部C类型(签名.返回类型) ~ " " ~ 签名.符号 ~ "(");
            if (签名.参数类型.length == 0)
                结果.put("void");
            else
            {
                foreach (i, 类型; 签名.参数类型)
                {
                    if (i)
                        结果.put(", ");
                    结果.put(外部C类型(类型));
                }
            }
            结果.put(");\n");
        }
        结果.put("\n");

        foreach (n; 程序.子)
        {
            if (n.类 != 节点类.声明)
                continue;
            结果.put("static yy_value " ~ 全局变量[n.名] ~ ";\n");
        }
        结果.put("\n");

        foreach (n; 程序.子)
        {
            if (n.类 != 节点类.函数定义 || n.外部)
                continue;
            结果.put(生成函数(n));
        }

        结果.put(生成主程序(程序));
        return 结果.data;
    }

    private string 生成函数(ref 节点 f)
    {
        重设函数状态();
        入域();

        auto b = appender!string;
        string[] 参名;
        foreach (p; f.名表)
            参名 ~= 新变量(p);

        发射(b, "static yy_value " ~ 函数名[函数标识(f)] ~ "(" ~ 函数签名(参名, true) ~ ")");
        发射(b, "{");
        缩进层++;
        发射(b, "yy_enter_function(" ~ C字符串(函数显示名(f)) ~ ");");
        根标记 = 开标记(b);
        foreach (p; 参名)
        {
            发射(b, "yy_retain(" ~ p ~ ");");
            发射(b, "yy_scope_bind(&" ~ p ~ ");");
        }
        foreach (ref s; f.子[0].子)
            生成语句(b, s);
        关标记(b, 根标记);
        发射(b, "yy_leave_function();");
        发射(b, "return yy_nil();");
        缩进层--;
        发射(b, "}");
        出域();

        return b.data ~ "\n";
    }

    /// 调用栈显示源级限定名，便于在跨模块错误中定位函数。
    private string 函数显示名(ref 节点 f)
    {
        return f.命名空间.length > 0 ? f.命名空间 ~ "·" ~ f.名 : f.名;
    }

    private string 生成主程序(ref 节点 程序)
    {
        重设函数状态();
        入域();

        auto b = appender!string;
        发射(b, "int main(void)");
        发射(b, "{");
        缩进层++;
        发射(b, "yy_init();");
        根标记 = 开标记(b);
        foreach (ref n; 程序.子)
        {
            if (n.类 == 节点类.声明)
                发射(b, "yy_register_global(&" ~ 全局变量[n.名] ~ ");");
        }
        foreach (ref n; 程序.子)
        {
            if (n.类 == 节点类.函数定义)
                continue;
            if (n.类 == 节点类.声明)
            {
                发射行映射(b, n);
                if (n.行 > 0)
                    发射(b, "yy_set_location(" ~ C字符串(n.文件) ~ ", " ~
                        to!string(n.行) ~ ", " ~ to!string(n.列) ~ ");");
                auto 值 = 声明值(b, n);
                发射(b, "yy_assign(&" ~ 全局变量[n.名] ~ ", " ~ 值 ~ ");");
                continue;
            }
            生成语句(b, n);
        }
        关标记(b, 根标记);
        发射(b, "yy_shutdown();");
        发射(b, "return 0;");
        缩进层--;
        发射(b, "}");
        出域();

        return b.data;
    }
}
