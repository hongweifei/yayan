module 后端.C.语句生成;

import std.array : appender, Appender;
import std.conv : to;

import 后端.C.生成基础;
import 后端.C.表达式生成;
import 后端.C.字面量 : C字符串;
import 前端.语法.节点访问者 : 接受;
import 前端.语法.语法树;
import 语言.类型 : 是表类型, 文本类型, 任意类型;

/// 语句生成：块、声明、赋值、输出、条件、循环、返回与跳转。
class C语句生成器 : C表达式生成器
{
    /// 生成一个带独立清理边界的 C 块。
    protected void 生成块(ref Appender!string b, ref 节点 组)
    {
        入域();
        发射(b, "{");
        缩进层++;
        auto 标记 = 开标记(b);
        foreach (ref s; 组.子)
            生成语句(b, s);
        关标记(b, 标记);
        缩进层--;
        发射(b, "}");
        出域();
    }

    /// 建立运行时作用域标记，并把它登记到当前清理栈。
    protected string 开标记(ref Appender!string b)
    {
        auto 标记 = 新标记();
        发射(b, "size_t " ~ 标记 ~ " = yy_scope_mark();");
        标记栈 ~= 标记;
        return 标记;
    }

    /// 释放一个作用域并把它从生成期清理栈中弹出。
    protected void 关标记(ref Appender!string b, string 标记)
    {
        发射(b, "yy_scope_release(" ~ 标记 ~ ");");
        if (标记栈.length == 0 || 标记栈[$ - 1] != 标记)
            throw new Exception("内部错误：清理标记顺序不一致。");
        标记栈 = 标记栈[0 .. $ - 1];
    }

    /// 求声明的初值。省略赋值时，表得到空表，其余类型得到空值。
    protected string 声明值(ref Appender!string b, ref 节点 n)
    {
        if (n.子.length > 0)
            return 求值(b, n.子[0]);
        if (是表类型(n.类型))
            return 临时值(b, "yy_arr_new()");
        return "yy_nil()";
    }

    /// 生成循环体，登记循环的体标记与可选的循环标记。
    protected void 生成循环体(ref Appender!string b, ref 节点 体, string 循环标记, bool 有循环标记)
    {
        发射(b, "{");
        缩进层++;
        入域();
        auto 体标记 = 开标记(b);
        循环上下文 上下文;
        上下文.体标记 = 体标记;
        上下文.循环标记 = 循环标记;
        上下文.有循环标记 = 有循环标记;
        循环栈 ~= 上下文;
        foreach (ref s; 体.子)
            生成语句(b, s);
        关标记(b, 体标记);
        循环栈 = 循环栈[0 .. $ - 1];
        出域();
        缩进层--;
        发射(b, "}");
    }

    /// 从当前最内层作用域开始，逐层释放到指定标记（含该标记）。
    protected void 释放至(ref Appender!string b, string 目标)
    {
        long 位置 = -1;
        foreach_reverse (i, 标记; 标记栈)
        {
            if (标记 == 目标)
            {
                位置 = cast(long)i;
                break;
            }
        }
        if (位置 < 0)
            throw new Exception("内部错误：未找到清理标记“" ~ 目标 ~ "”。");
        for (long i = cast(long)标记栈.length - 1; i >= 位置; --i)
            发射(b, "yy_scope_release(" ~ 标记栈[cast(size_t)i] ~ ");");
    }

    /// 生成跳出语句：先释放循环体及其内层作用域，再退出循环。
    protected void 生成跳出(ref Appender!string b)
    {
        if (循环栈.length == 0)
            throw new Exception("内部错误：跳出语句不在循环内。");
        auto 上下文 = 循环栈[$ - 1];
        释放至(b, 上下文.体标记);
        if (上下文.有循环标记)
            发射(b, "yy_scope_release(" ~ 上下文.循环标记 ~ ");");
        发射(b, "break;");
    }

    /// 生成继续语句：释放本轮循环体，保留循环自身的变量。
    protected void 生成继续(ref Appender!string b)
    {
        if (循环栈.length == 0)
            throw new Exception("内部错误：继续语句不在循环内。");
        释放至(b, 循环栈[$ - 1].体标记);
        发射(b, "continue;");
    }

    /// 判断一个表达式是不是对当前函数的直接调用，且实参与形参个数一致。
    private bool 是自尾调用(ref 节点 调用)
    {
        if (调用.类 != 节点类.调用)
            return false;
        if (当前函数键.length == 0 || 函数标识(调用) != 当前函数键)
            return false;
        return 调用.子.length == 当前参数名.length;
    }

    /// 生成自尾调用：求值并保留实参，释放本层作用域，把实参写回形参后跳回函数入口。
    private void 生成尾调用(ref Appender!string b, ref 节点 调用)
    {
        string[] 实参;
        foreach (a; 调用.子)
        {
            auto 值 = 求值(b, a);
            auto 临时 = 新临时();
            发射(b, "yy_value " ~ 临时 ~ " = yy_retain(" ~ 值 ~ ");");
            实参 ~= 临时;
        }
        发射(b, "yy_scope_release(" ~ 根标记 ~ ");");
        foreach (i, p; 当前参数名)
            发射(b, p ~ " = " ~ 实参[i] ~ ";");
        发射(b, "goto " ~ 尾重入标签 ~ ";");
    }

    /// 生成返回语句：先取得返回值的独立所有权，再释放当前函数的全部局部值。
    protected void 生成返回(ref Appender!string b, string 值)
    {
        auto 结果 = 新返回值();
        发射(b, "yy_value " ~ 结果 ~ " = yy_retain(" ~ 值 ~ ");");
        发射(b, "yy_scope_release(" ~ 根标记 ~ ");");
        发射(b, "yy_leave_function();");
        发射(b, "return " ~ 结果 ~ ";");
    }

    protected void 生成语句(ref Appender!string b, ref 节点 n)
    {
        if (n.行 > 0 && n.类 != 节点类.语句组 && n.类 != 节点类.函数定义 && n.类 != 节点类.注释)
        {
            发射行映射(b, n);
            发射(b, "yy_set_location(" ~ C字符串(n.文件) ~ ", " ~
                to!string(n.行) ~ ", " ~ to!string(n.列) ~ ");");
        }
        当前缓冲 = &b;
        接受(n, this);
    }

    void 访问程序(ref 节点 n)
    {
        throw new Exception("内部错误：程序节点不能直接生成。");
    }

    void 访问语句组(ref 节点 n)
    {
        生成块(*当前缓冲, n);
    }

    void 访问声明(ref 节点 n)
    {
        auto 值 = 声明值(*当前缓冲, n);
        auto c = 新变量(n.名);
        发射(*当前缓冲, "yy_value " ~ c ~ " = yy_nil();");
        发射(*当前缓冲, "yy_scope_bind(&" ~ c ~ ");");
        发射(*当前缓冲, "yy_assign(&" ~ c ~ ", " ~ 值 ~ ");");
    }

    void 访问赋值(ref 节点 n)
    {
        if (可原地追加(n))
        {
            auto c = 查变量(n.名);
            auto 右 = n.子[0].子[1];
            if (是文本本转换右值(右))
            {
                auto 值 = 求值(*当前缓冲, 右.子[0]);
                发射(*当前缓冲, "yy_text_append_text(&" ~ c ~ ", " ~ 值 ~ ");");
            }
            else
            {
                auto 值 = 求值(*当前缓冲, 右);
                发射(*当前缓冲, "yy_text_append(&" ~ c ~ ", " ~ 值 ~ ");");
            }
            return;
        }
        auto 值 = 求值(*当前缓冲, n.子[0]);
        auto c = 查变量(n.名);
        发射(*当前缓冲, "yy_assign(&" ~ c ~ ", " ~ 值 ~ ");");
    }

    /// 识别“变量等于自身加无副作用右值”，交给运行库原地追加。
    bool 可原地追加(ref 节点 n)
    {
        if (n.子.length != 1 || n.子[0].类 != 节点类.二元)
            return false;
        auto 二元 = n.子[0];
        if (二元.名 != "加" || 二元.子.length != 2)
            return false;
        if (二元.子[0].类 != 节点类.名称 || 二元.子[0].名 != n.名)
            return false;
        if (二元.子[0].符号 != n.符号)
            return false;
        if (二元.子[0].类型.length > 0 && 二元.子[0].类型 != 文本类型 &&
            二元.子[0].类型 != 任意类型)
            return false;
        return 可原地追加右值(二元.子[1]);
    }

    /// 识别无副作用的内置文本转换调用。
    bool 是文本本转换右值(ref 节点 n)
    {
        if (n.类 != 节点类.调用 || n.名 != "文本" || n.子.length != 1)
            return false;
        if (函数标识(n) in 函数名)
            return false;
        switch (n.子[0].类)
        {
            case 节点类.名称:
            case 节点类.字面文:
            case 节点类.字面数:
            case 节点类.字面真伪:
            case 节点类.字面空:
                return true;
            default:
                return false;
        }
    }

    /// 判断右值是否无副作用，且可直接作为文本追加的来源。
    bool 可原地追加右值(ref 节点 n)
    {
        switch (n.类)
        {
            case 节点类.字面文:
            case 节点类.字面数:
            case 节点类.名称:
                return true;
            case 节点类.调用:
                return 是文本本转换右值(n);
            default:
                return false;
        }
    }

    void 访问输出(ref 节点 n)
    {
        foreach (a; n.子)
        {
            auto v = 求值(*当前缓冲, a);
            发射(*当前缓冲, "yy_print_value(" ~ v ~ ");");
        }
        发射(*当前缓冲, "yy_print_newline();");
    }

    void 访问条件(ref 节点 n)
    {
        auto c = 求值(*当前缓冲, n.子[0]);
        发射(*当前缓冲, "if (yy_truth(" ~ c ~ "))");
        生成块(*当前缓冲, n.子[1]);
        if (n.子.length > 2)
        {
            发射(*当前缓冲, "else");
            生成块(*当前缓冲, n.子[2]);
        }
    }

    void 访问当循环(ref 节点 n)
    {
        ref Appender!string b = *当前缓冲;
        发射(b, "while (1)");
        发射(b, "{");
        缩进层++;
        入域();
        auto 体标记 = 开标记(b);
        循环上下文 上下文;
        上下文.体标记 = 体标记;
        上下文.循环标记 = "";
        上下文.有循环标记 = false;
        循环栈 ~= 上下文;
        auto c = 求值(b, n.子[0]);
        发射(b, "if (!yy_truth(" ~ c ~ "))");
        发射(b, "{");
        缩进层++;
        生成跳出(b);
        缩进层--;
        发射(b, "}");
        foreach (ref s; n.子[1].子)
            生成语句(b, s);
        关标记(b, 体标记);
        循环栈 = 循环栈[0 .. $ - 1];
        出域();
        缩进层--;
        发射(b, "}");
    }

    void 访问计数循环(ref 节点 n)
    {
        auto 循环标记 = 开标记(*当前缓冲);
        auto 起 = 求值(*当前缓冲, n.子[0]);
        auto 止 = 求值(*当前缓冲, n.子[1]);
        auto 终 = 临时值(*当前缓冲, "yy_retain(" ~ 止 ~ ")");
        入域();
        auto 变 = 新变量(n.名);
        发射(*当前缓冲, "yy_value " ~ 变 ~ " = yy_nil();");
        发射(*当前缓冲, "yy_scope_bind(&" ~ 变 ~ ");");
        发射(*当前缓冲, "yy_assign(&" ~ 变 ~ ", " ~ 起 ~ ");");
        发射(*当前缓冲, "for (; yy_truth(yy_le(" ~ 变 ~ ", " ~ 终 ~ ")); yy_increment(&" ~ 变 ~ "))");
        生成循环体(*当前缓冲, n.子[2], 循环标记, true);
        出域();
        关标记(*当前缓冲, 循环标记);
    }

    void 访问遍历循环(ref 节点 n)
    {
        ref Appender!string b = *当前缓冲;
        auto 循环标记 = 开标记(b);
        auto 表 = 求值(b, n.子[0]);
        auto 表v = 临时值(b, "yy_retain(" ~ 表 ~ ")");
        auto 序v = 新临时();
        发射(b, "for (int " ~ 序v ~ " = 0; " ~ 序v ~ " < yy_arr_count(" ~ 表v ~ "); ++" ~ 序v ~ ")");
        发射(b, "{");
        缩进层++;
        入域();
        auto 体标记 = 开标记(b);
        auto 项v = 新变量(n.名);
        循环上下文 上下文;
        上下文.体标记 = 体标记;
        上下文.循环标记 = 循环标记;
        上下文.有循环标记 = true;
        循环栈 ~= 上下文;
        发射(b, "yy_value " ~ 项v ~ " = yy_arr_at_int(" ~ 表v ~ ", " ~ 序v ~ ");");
        发射(b, "yy_scope_bind(&" ~ 项v ~ ");");
        foreach (ref s; n.子[1].子)
            生成语句(b, s);
        关标记(b, 体标记);
        循环栈 = 循环栈[0 .. $ - 1];
        出域();
        缩进层--;
        发射(b, "}");
        关标记(b, 循环标记);
    }

    void 访问返回(ref 节点 n)
    {
        if (尾重入标签.length > 0 && 是自尾调用(n.子[0]))
        {
            生成尾调用(*当前缓冲, n.子[0]);
            return;
        }
        auto v = 求值(*当前缓冲, n.子[0]);
        生成返回(*当前缓冲, v);
    }

    void 访问跳出(ref 节点 n)
    {
        生成跳出(*当前缓冲);
    }

    void 访问继续(ref 节点 n)
    {
        生成继续(*当前缓冲);
    }

    void 访问注释(ref 节点 n)
    {
    }

    void 访问表达式语句(ref 节点 n)
    {
        auto v = 求值(*当前缓冲, n.子[0]);
        发射(*当前缓冲, "(void)(" ~ v ~ ");");
    }

    void 访问函数定义(ref 节点 n)
    {
    }
}
