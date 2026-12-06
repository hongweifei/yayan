module 后端.C.表达式生成;

import std.array : appender, Appender;
import std.conv : to;

import 后端.C.字面量;
import 后端.C.生成基础;
import 前端.语法.语法树;
import 语言.内置;

/// 表达式生成：字面量、名称、一元、二元、调用、表字面与短路运算。
class C表达式生成器 : C生成基础
{
    protected string 求值(ref Appender!string b, const ref 节点 n)
    {
        final switch (n.类)
        {
            case 节点类.字面数:
                return "yy_num(" ~ 双精度字面量(n.数) ~ ")";

            case 节点类.字面文:
                return "yy_text_static(" ~ C字符串(n.文) ~ ")";

            case 节点类.字面真伪:
                return n.布尔 ? "yy_bool(1)" : "yy_bool(0)";

            case 节点类.字面空:
                return "yy_nil()";

            case 节点类.名称:
                if (是内置常量(n.名))
                    return "yy_num(" ~ 内置常量[n.名] ~ ")";
                return 临时值(b, "yy_retain(" ~ 查变量(n.名) ~ ")");

            case 节点类.一元:
            {
                auto a = 求值(b, n.子[0]);
                auto 调 = n.名 == "负" ? "yy_neg" : "yy_not";
                return 临时值(b, 调 ~ "(" ~ a ~ ")");
            }

            case 节点类.二元:
                return 求二元(b, n);

            case 节点类.调用:
            {
                string[] 实参;
                foreach (a; n.子)
                    实参 ~= 求值(b, a);
                auto 调用 = appender!string;
                auto 键 = 函数标识(n);
                if (键 in 函数名)
                {
                    调用.put(函数名[键]);
                    调用.put("(");
                    foreach (i, a; 实参)
                    {
                        if (i)
                            调用.put(", ");
                        调用.put(a);
                    }
                    调用.put(")");
                }
                else
                {
                    auto 数组 = appender!string;
                    if (实参.length == 0)
                        数组.put("NULL");
                    else
                    {
                        数组.put("(yy_value[]){");
                        foreach (i, a; 实参)
                        {
                            if (i)
                                数组.put(", ");
                            数组.put(a);
                        }
                        数组.put("}");
                    }
                    调用.put("yy_call(" ~ C字符串(n.名) ~ ", " ~ 数组.data ~ ", " ~
                        to!string(实参.length) ~ ")");
                }
                return 临时值(b, 调用.data);
            }

            case 节点类.表字面:
            {
                auto t = 临时值(b, "yy_arr_new()");
                foreach (a; n.子)
                {
                    auto v = 求值(b, a);
                    发射(b, "yy_arr_push(" ~ t ~ ", " ~ v ~ ");");
                }
                return t;
            }

            case 节点类.程序, 节点类.语句组, 节点类.声明, 节点类.赋值, 节点类.输出,
                 节点类.条件, 节点类.当循环, 节点类.计数循环, 节点类.遍历循环,
                 节点类.函数定义, 节点类.返回, 节点类.跳出, 节点类.继续, 节点类.注释,
                 节点类.表达式语句:
                throw new Exception("内部错误：语句出现在表达式位置。");
        }
    }

    protected string 求二元(ref Appender!string b, const ref 节点 n)
    {
        if (n.名 == "且" || n.名 == "或")
            return 求短路(b, n);

        auto 左 = 求值(b, n.子[0]);
        auto 右 = 求值(b, n.子[1]);

        string 调;
        switch (n.名)
        {
            case "加": 调 = "yy_add"; break;
            case "减": 调 = "yy_sub"; break;
            case "乘": 调 = "yy_mul"; break;
            case "除": 调 = "yy_div"; break;
            case "余": 调 = "yy_mod"; break;
            case "幂": 调 = "yy_pow"; break;
            case "大于": 调 = "yy_gt"; break;
            case "小于": 调 = "yy_lt"; break;
            case "大于等于": 调 = "yy_ge"; break;
            case "小于等于": 调 = "yy_le"; break;
            case "等于": 调 = "yy_eq"; break;
            case "不等于": 调 = "yy_ne"; break;
            default:
                throw new Exception("内部错误：未知运算“" ~ n.名 ~ "”。");
        }
        return 临时值(b, 调 ~ "(" ~ 左 ~ ", " ~ 右 ~ ")");
    }

    /// 把已经产生新所有权的表达式写入一个受当前作用域管理的临时变量。
    protected string 临时值(ref Appender!string b, string 表达式)
    {
        auto t = 新临时();
        发射(b, "yy_value " ~ t ~ " = " ~ 表达式 ~ ";");
        发射(b, "yy_scope_bind(&" ~ t ~ ");");
        return t;
    }

    protected string 求短路(ref Appender!string b, const ref 节点 n)
    {
        auto 左 = 求值(b, n.子[0]);
        auto t = 新临时();
        发射(b, "yy_value " ~ t ~ " = yy_bool(" ~ (n.名 == "且" ? "0" : "1") ~ ");");
        发射(b, "yy_scope_bind(&" ~ t ~ ");");
        if (n.名 == "且")
            发射(b, "if (yy_truth(" ~ 左 ~ "))");
        else
            发射(b, "if (!yy_truth(" ~ 左 ~ "))");
        发射(b, "{");
        缩进层++;
        auto 体标记 = 新标记();
        发射(b, "size_t " ~ 体标记 ~ " = yy_scope_mark();");
        auto 右 = 求值(b, n.子[1]);
        发射(b, "yy_assign(&" ~ t ~ ", " ~ 右 ~ ");");
        发射(b, "yy_scope_release(" ~ 体标记 ~ ");");
        缩进层--;
        发射(b, "}");
        return t;
    }
}
