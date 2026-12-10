module 后端.C.表达式生成;

import std.array : appender, Appender;
import std.algorithm.searching : canFind;
import std.conv : to;

import 后端.C.字面量;
import 后端.C.生成基础;
import 前端.语法.节点访问者 : 节点访问者, 接受;
import 前端.语法.语法树;
import 语言.内置;
import 语言.类型 : 数值类型, 整数类型, 长整数类型, 地址类型, 字节类型,
    映射类型, 枚举类型;

/// 表达式生成：字面量、名称、一元、二元、调用、表字面与短路运算。
abstract class C表达式生成器 : C生成基础, 节点访问者
{
    protected Appender!string* 当前缓冲;
    private string 求值结果;

    protected string 求值(ref Appender!string b, ref 节点 n)
    {
        当前缓冲 = &b;
        求值结果 = "";
        接受(n, this);
        return 求值结果;
    }

    void 访问字面数(ref 节点 n)
    {
        if (n.类型 == 整数类型)
            求值结果 = "yy_int(" ~ 整数字面量(cast(int)
                (n.有整数值 ? n.整数值 : cast(ulong)n.数)) ~ ")";
        else if (n.类型 == 字节类型)
            求值结果 = "yy_byte(" ~ 整数字面量(cast(int)
                (n.有整数值 ? n.整数值 : cast(ulong)n.数)) ~ ")";
        else if (n.类型 == 长整数类型)
        {
            if (n.有整数值)
                求值结果 = "yy_long(INT64_C(" ~ to!string(n.整数值) ~ "))";
            else
                求值结果 = "yy_long((int64_t)" ~ 双精度字面量(n.数) ~ ")";
        }
        else if (n.类型 == 地址类型)
        {
            if (n.有整数值)
                求值结果 = "yy_address(UINT64_C(" ~ to!string(n.整数值) ~ "))";
            else
                求值结果 = "yy_address((uint64_t)" ~ 双精度字面量(n.数) ~ ")";
        }
        else
            求值结果 = "yy_num(" ~ 双精度字面量(n.数) ~ ")";
    }

    void 访问字面文(ref 节点 n)
    {
        求值结果 = "yy_text_static(" ~ C字符串(n.文) ~ ")";
    }

    void 访问字面真伪(ref 节点 n)
    {
        求值结果 = n.布尔 ? "yy_bool(1)" : "yy_bool(0)";
    }

    void 访问字面空(ref 节点 n)
    {
        求值结果 = "yy_nil()";
    }

    void 访问名称(ref 节点 n)
    {
        if (是内置常量(n.名))
            求值结果 = "yy_num(" ~ 内置常量[n.名] ~ ")";
        else
            求值结果 = 临时值(*当前缓冲, "yy_retain(" ~ 查变量(n.名) ~ ")");
    }

    void 访问一元(ref 节点 n)
    {
        if (n.名 == "负" && n.子[0].类 == 节点类.字面数 && n.子[0].有整数值 &&
            n.子[0].整数值 == 9_223_372_036_854_775_808UL)
        {
            求值结果 = "yy_long(INT64_MIN)";
            return;
        }
        if (n.名 == "负" && n.类型 == 整数类型 &&
            n.子[0].类 == 节点类.字面数 && n.子[0].有整数值 &&
            n.子[0].整数值 == 2_147_483_648UL)
        {
            求值结果 = "yy_int(INT32_MIN)";
            return;
        }
        auto a = 求值(*当前缓冲, n.子[0]);
        string 调;
        switch (n.名)
        {
            case "负": 调 = "yy_neg"; break;
            case "取反": 调 = "yy_bit_not"; break;
            default: 调 = "yy_not"; break;
        }
        if (n.名 == "负" && n.类型 == 数值类型)
            a = "yy_num_value(" ~ a ~ ")";
        求值结果 = 临时值(*当前缓冲, 调 ~ "(" ~ a ~ ")");
    }

    void 访问二元(ref 节点 n)
    {
        求值结果 = 求二元(*当前缓冲, n);
    }

    void 访问调用(ref 节点 n)
    {
        if (n.名 == "文本" && n.子.length == 1 && !(函数标识(n) in 函数名))
        {
            auto 值 = 求值(*当前缓冲, n.子[0]);
            求值结果 = 临时值(*当前缓冲, "yy_text_of(" ~ 值 ~ ")");
            return;
        }
        if (n.名 == "取映射")
        {
            auto 映射 = 求值(*当前缓冲, n.子[0]);
            auto 键 = 求值(*当前缓冲, n.子[1]);
            求值结果 = 临时值(*当前缓冲, "yy_map_get(" ~ 映射 ~ ", " ~ 键 ~ ")");
            return;
        }
        if (n.名 == "置映射")
        {
            auto 映射 = 求值(*当前缓冲, n.子[0]);
            auto 键 = 求值(*当前缓冲, n.子[1]);
            auto 值 = 求值(*当前缓冲, n.子[2]);
            求值结果 = 临时值(*当前缓冲, "yy_nil()");
            发射(*当前缓冲, "yy_map_set(" ~ 映射 ~ ", " ~ 键 ~ ", " ~ 值 ~ ");");
            return;
        }
        if (n.名 == "映射含键")
        {
            auto 映射 = 求值(*当前缓冲, n.子[0]);
            auto 键 = 求值(*当前缓冲, n.子[1]);
            求值结果 = 临时值(*当前缓冲, "yy_map_has(" ~ 映射 ~ ", " ~ 键 ~ ")");
            return;
        }
        if (n.名 == "映射长度")
        {
            auto 映射 = 求值(*当前缓冲, n.子[0]);
            求值结果 = 临时值(*当前缓冲, "yy_map_length(" ~ 映射 ~ ")");
            return;
        }
        if (n.名 == "映射键" || n.名 == "映射值")
        {
            auto 映射 = 求值(*当前缓冲, n.子[0]);
            auto 调 = n.名 == "映射键" ? "yy_map_keys" : "yy_map_values";
            求值结果 = 临时值(*当前缓冲, 调 ~ "(" ~ 映射 ~ ")");
            return;
        }
        if (n.名 == "枚举名")
        {
            auto 枚举 = 求值(*当前缓冲, n.子[0]);
            求值结果 = 临时值(*当前缓冲, "yy_enum_name(" ~ 枚举 ~ ")");
            return;
        }
        if (n.名 == "枚举序")
        {
            auto 枚举 = 求值(*当前缓冲, n.子[0]);
            求值结果 = 临时值(*当前缓冲, "yy_enum_order(" ~ 枚举 ~ ")");
            return;
        }
        if (n.名 == "取载荷")
        {
            if (n.字段序号 <= 0 || n.数 <= 0)
                throw new Exception("内部错误：取载荷缺少案例序号或字段序号。");
            auto 枚举值 = 求值(*当前缓冲, n.子[0]);
            求值结果 = 临时值(*当前缓冲,
                "yy_enum_payload(" ~ 枚举值 ~ ", " ~ to!string(n.数) ~ ", " ~
                to!string(n.字段序号 - 1) ~ ", " ~ C字符串(n.文) ~ ")");
            return;
        }
        if (n.名 == "取字段")
        {
            if (n.字段序号 <= 0)
                throw new Exception("内部错误：取字段缺少字段序号。");
            auto 记录 = 求值(*当前缓冲, n.子[0]);
            求值结果 = 临时值(*当前缓冲, "yy_arr_at_int(" ~ 记录 ~ ", " ~
                to!string(n.字段序号 - 1) ~ ")");
            return;
        }
        if (n.名 == "置字段")
        {
            if (n.字段序号 <= 0)
                throw new Exception("内部错误：置字段缺少字段序号。");
            auto 记录 = 求值(*当前缓冲, n.子[0]);
            auto 值 = 求值(*当前缓冲, n.子[2]);
            求值结果 = 临时值(*当前缓冲,
                "yy_call(\"置项\", (yy_value[]){ " ~ 记录 ~ ", yy_num(" ~
                to!string(n.字段序号) ~ "), " ~ 值 ~ " }, 3)");
            return;
        }
        string[] 实参;
        foreach (a; n.子)
            实参 ~= 求值(*当前缓冲, a);
        auto 调用 = appender!string;
        auto 键 = 函数标识(n);
        if (键 in 外部函数表)
        {
            auto 签名 = 外部函数表[键];
            auto C实参 = appender!string;
            foreach (i, 类型; 签名.参数类型)
            {
                if (i)
                    C实参.put(", ");
                C实参.put(外部实参(类型, 实参[i]));
            }
            if (签名.返回类型 == "空")
            {
                发射(*当前缓冲, 签名.符号 ~ "(" ~ C实参.data ~ ");");
                求值结果 = 临时值(*当前缓冲, "yy_nil()");
            }
            else
            {
                auto C调用 = 签名.符号 ~ "(" ~ C实参.data ~ ")";
                switch (签名.返回类型)
                {
                    case "数值":
                        求值结果 = 临时值(*当前缓冲, "yy_num(" ~ C调用 ~ ")");
                        break;
                    case "整数":
                        求值结果 = 临时值(*当前缓冲, "yy_int(" ~ C调用 ~ ")");
                        break;
                    case "长整数":
                        求值结果 = 临时值(*当前缓冲, "yy_long(" ~ C调用 ~ ")");
                        break;
                    case "地址":
                        求值结果 = 临时值(*当前缓冲, "yy_address(" ~ C调用 ~ ")");
                        break;
                    case "字节":
                        求值结果 = 临时值(*当前缓冲, "yy_byte(" ~ C调用 ~ ")");
                        break;
                    case "真伪":
                        求值结果 = 临时值(*当前缓冲, "yy_bool(" ~ C调用 ~ ")");
                        break;
                    default:
                        throw new Exception("外部函数不支持返回类型“" ~ 签名.返回类型 ~ "”。");
                }
            }
            return;
        }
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
        求值结果 = 临时值(*当前缓冲, 调用.data);
    }

    /// 把装箱实参转换为外部 C 函数要求的标量类型。
    private string 外部实参(string 类型, string 值)
    {
        switch (类型)
        {
            case "数值": return "yy_get_num(" ~ 值 ~ ")";
            case "整数": return "yy_get_int(" ~ 值 ~ ")";
            case "长整数": return "yy_get_long(" ~ 值 ~ ")";
            case "地址": return "yy_get_address(" ~ 值 ~ ")";
            case "字节": return "yy_get_byte(" ~ 值 ~ ")";
            case "真伪": return "yy_truth(" ~ 值 ~ ")";
            default:
                throw new Exception("外部函数不支持参数类型“" ~ 类型 ~ "”。");
        }
    }

    void 访问表字面(ref 节点 n)
    {
        if (n.名 == 映射类型)
        {
            auto 类型名 = n.类型.length > 0 ? n.类型 : 映射类型;
            auto t = 临时值(*当前缓冲, "yy_map_new(" ~ C字符串(类型名) ~ ")");
            for (size_t i = 0; i + 1 < n.子.length; i += 2)
            {
                auto 键 = 求值(*当前缓冲, n.子[i]);
                auto 值 = 求值(*当前缓冲, n.子[i + 1]);
                发射(*当前缓冲, "yy_map_set(" ~ t ~ ", " ~ 键 ~ ", " ~ 值 ~ ");");
            }
            求值结果 = t;
            return;
        }
        string 构造 = "yy_arr_new()";
        if (n.类型.length > 0)
        {
            auto 记录名 = n.类型.canFind("{") ? "记录" : n.类型;
            构造 = "yy_arr_new_record(" ~ C字符串(记录名) ~ ")";
        }
        auto t = 临时值(*当前缓冲, 构造);
        foreach (a; n.子)
        {
            auto v = 求值(*当前缓冲, a);
            发射(*当前缓冲, "yy_arr_push(" ~ t ~ ", " ~ v ~ ");");
        }
        求值结果 = t;
    }

    void 访问记录定义(ref 节点 n)
    {
    }

    void 访问映射定义(ref 节点 n)
    {
    }

    void 访问枚举定义(ref 节点 n)
    {
    }

    void 访问细化定义(ref 节点 n)
    {
    }

    void 访问细化校验(ref 节点 n)
    {
        auto 值 = 求值(*当前缓冲, n.子[0]);
        求值结果 = 临时值(*当前缓冲,
            "yy_refine(" ~ 值 ~ ", " ~ 校验调用(n.函数键, 值) ~ ", " ~
            C字符串(n.文) ~ ")");
    }

    /// 生成对校验函数的直接调用。校验函数在语法分析阶段已经解析为函数键。
    private string 校验调用(string 函数键, string 实参)
    {
        if (!(函数键 in 函数名))
            throw new Exception("内部错误：找不到校验函数“" ~ 函数键 ~ "”。");
        return 函数名[函数键] ~ "(" ~ 实参 ~ ")";
    }

    void 访问类型判断(ref 节点 n)
    {
        if (n.函数键.length > 0 && n.结论 != "真" && n.结论 != "假")
        {
            auto 值 = 求值(*当前缓冲, n.子[0]);
            auto 调 = 临时值(*当前缓冲, 校验调用(n.函数键, 值));
            求值结果 = 临时值(*当前缓冲,
                n.名 == "不是" ? "yy_not(" ~ 调 ~ ")" : 调);
            return;
        }
        if (n.结论 == "真")
        {
            求值结果 = "yy_bool(1)";
            return;
        }
        if (n.结论 == "假")
        {
            求值结果 = "yy_bool(0)";
            return;
        }
        auto 值 = 求值(*当前缓冲, n.子[0]);
        auto 调用 = "yy_type_is(" ~ 值 ~ ", " ~ C字符串(n.类型) ~ ")";
        求值结果 = 临时值(*当前缓冲,
            n.名 == "不是" ? "yy_not(" ~ 调用 ~ ")" : 调用);
    }

    void 访问枚举字面(ref 节点 n)
    {
        if (n.类型.length == 0 || n.类型 == 枚举类型 || n.数 < 1)
            throw new Exception("内部错误：枚举字面量缺少目标枚举类型。");
        if (n.子.length == 0)
        {
            求值结果 = "yy_enum_value(" ~ C字符串(n.类型) ~ ", " ~ C字符串(n.文) ~ ", " ~
                to!string(n.数) ~ ")";
            return;
        }
        auto 载荷 = 临时值(*当前缓冲, "yy_arr_new()");
        foreach (子; n.子)
        {
            auto 值 = 求值(*当前缓冲, 子);
            发射(*当前缓冲, "yy_arr_push(" ~ 载荷 ~ ", " ~ 值 ~ ");");
        }
        求值结果 = 临时值(*当前缓冲,
            "yy_enum_value_with(" ~ C字符串(n.类型) ~ ", " ~ C字符串(n.文) ~ ", " ~
            to!string(n.数) ~ ", " ~ 载荷 ~ ")");
    }

    protected string 求二元(ref Appender!string b, ref 节点 n)
    {
        if (n.名 == "且" || n.名 == "或")
            return 求短路(b, n);

        auto 左 = 求值(b, n.子[0]);
        auto 右 = 求值(b, n.子[1]);

        bool 数值上下文 = n.类型 == 数值类型 &&
            (n.名 == "加" || n.名 == "减" || n.名 == "乘" ||
             n.名 == "除以" || n.名 == "除" || n.名 == "余" || n.名 == "幂");
        if (数值上下文)
        {
            左 = "yy_num_value(" ~ 左 ~ ")";
            右 = "yy_num_value(" ~ 右 ~ ")";
        }

        string 调;
        switch (n.名)
        {
            case "加": 调 = "yy_add"; break;
            case "加入": 调 = "yy_join"; break;
            case "追加": 调 = "yy_join"; break;
            case "减": 调 = "yy_sub"; break;
            case "乘": 调 = "yy_mul"; break;
            case "除以": 调 = "yy_div"; break;
            // “甲除乙”是“以甲除乙”，被除数是乙，除数是甲。
            case "除": 调 = "yy_div_by"; break;
            case "余": 调 = "yy_mod"; break;
            case "幂": 调 = "yy_pow"; break;
            case "大于": 调 = "yy_gt"; break;
            case "小于": 调 = "yy_lt"; break;
            case "大于等于": 调 = "yy_ge"; break;
            case "小于等于": 调 = "yy_le"; break;
            case "等于": 调 = "yy_eq"; break;
            case "异或": 调 = "yy_log_xor"; break;
            case "不等于": 调 = "yy_ne"; break;
            case "按位与": 调 = "yy_bit_and"; break;
            case "按位或": 调 = "yy_bit_or"; break;
            case "按位异或": 调 = "yy_bit_xor"; break;
            case "左移": 调 = "yy_shift_left"; break;
            case "右移": 调 = "yy_shift_right"; break;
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

    protected string 求短路(ref Appender!string b, ref 节点 n)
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
