module 前端.类型.检查器.类型规则;

import std.string : indexOf, startsWith, endsWith;

import 语言.语法树;
import 前端.语义.符号表 : 记录定义, 映射定义, 枚举定义, 细化定义;
import 语言.类型;

/// 类型名称、记录与映射签名、字段布局和赋值兼容规则。
mixin template 类型规则检查()
{
    private bool 已知类型(string 类型)
    {
        类型 = 规范类型名(类型);
        if (是表类型(类型))
        {
            if (类型 == 表类型)
                return true;
            auto 元素 = 表元素类型(类型);
            return 元素.length > 0 && 已知类型(元素);
        }
        if (是映射签名(类型))
        {
            string 键类型;
            string 值类型;
            if (!解析映射签名(类型, 键类型, 值类型))
                return false;
            return 已知类型(键类型) && 已知类型(值类型);
        }
        return 是类型名(类型) || 是记录类型名(类型) || 是映射类型名(类型) ||
            是枚举类型名(类型) || 是细化类型名(类型);
    }

    private bool 是细化类型名(string 类型)
    {
        细化定义 定义;
        return 符号.取细化(类型, 定义);
    }

    /// 细化类型的基础类型；不是细化类型时原样返回。
    private string 细化基础(string 类型)
    {
        类型 = 规范类型名(类型);
        细化定义 定义;
        if (符号.取细化(类型, 定义))
            return 规范类型名(定义.基础类型);
        return 类型;
    }

    private bool 是记录类型名(string 类型)
    {
        记录定义 定义;
        return 符号.取记录(类型, 定义);
    }

    private bool 是映射类型名(string 类型)
    {
        映射定义 定义;
        return 符号.取映射(类型, 定义);
    }

    private bool 是枚举类型名(string 类型)
    {
        枚举定义 定义;
        return 符号.取枚举(类型, 定义);
    }

    private string 映射签名(string 键类型, string 值类型)
    {
        return "映射{" ~ 键类型 ~ ":" ~ 值类型 ~ "}";
    }

    private bool 是映射签名(string 类型)
    {
        return 类型.length > "映射{}".length &&
            类型[0 .. "映射{".length] == "映射{" &&
            类型[$ - 1] == '}';
    }

    private bool 解析映射签名(string 类型, out string 键类型, out string 值类型)
    {
        键类型 = "";
        值类型 = "";
        if (!是映射签名(类型))
            return false;
        auto 内容 = 类型["映射{".length .. $ - 1];
        auto 位置 = 内容.indexOf(":");
        if (位置 < 0)
            return false;
        键类型 = 内容[0 .. 位置];
        值类型 = 内容[位置 + 1 .. $];
        return 键类型.length > 0 && 值类型.length > 0;
    }

    private int 字段索引(记录定义 定义, string 字段)
    {
        foreach (i, 名; 定义.字段名)
        {
            if (名 == 字段)
                return cast(int) i;
        }
        return -1;
    }

    private int 字段索引(ref 节点 值, string 字段)
    {
        foreach (i, 名; 值.名表)
        {
            if (名 == 字段)
                return cast(int) i;
        }
        return -1;
    }

    /// 细化类型按其基础类型参与字段访问与类型判断。
    private string 解开细化类型(string 类型)
    {
        for (;;)
        {
            细化定义 细化;
            if (!符号.取细化(类型, 细化))
                return 类型;
            类型 = 细化.基础类型;
        }
    }

    /// 同时支持具名记录与字面量推断出的结构记录。
    private bool 取记录字段(string 记录, string 字段, out string 字段类型, out int 位置,
        ref 节点 来源)
    {
        记录 = 解开细化类型(记录);
        记录定义 定义;
        if (符号.取记录(记录, 定义))
        {
            位置 = 字段索引(定义, 字段);
            if (位置 < 0)
            {
                类型错误(来源, "记录“" ~ 记录 ~ "”没有字段“" ~ 字段 ~ "”。");
                return false;
            }
            字段类型 = 定义.字段类型[位置];
            return true;
        }
        if (是记录签名(记录))
        {
            auto 字段表 = 解析记录签名(记录);
            foreach (i, 项; 字段表)
            {
                if (项.名 == 字段)
                {
                    位置 = cast(int) i;
                    字段类型 = 项.类型;
                    return true;
                }
            }
            类型错误(来源, "记录“" ~ 记录 ~ "”没有字段“" ~ 字段 ~ "”。");
            return false;
        }
        if (记录 == 记录类型)
        {
            类型错误(来源, "“记录”没有字段布局；字段访问需要具名记录或结构记录。");
            return false;
        }
        类型错误(来源, "类型不匹配：字段访问需要记录，却得到“" ~ 记录 ~ "”。");
        return false;
    }

    private struct 记录字段项
    {
        string 名;
        string 类型;
    }

    private 记录字段项[] 解析记录签名(string 类型)
    {
        记录字段项[] 结果;
        if (!类型.startsWith("记录{") || !类型.endsWith("}"))
            return 结果;
        auto 内容 = 类型["记录{".length .. $ - 1];
        size_t 起;
        int 层数;
        foreach (i, c; 内容)
        {
            if (c == '{')
                层数++;
            else if (c == '}')
                层数--;
            else if (c == ',' && 层数 == 0)
            {
                结果 ~= 解析字段项(内容[起 .. i]);
                起 = i + 1;
            }
        }
        if (起 < 内容.length)
            结果 ~= 解析字段项(内容[起 .. $]);
        return 结果;
    }

    private 记录字段项 解析字段项(string 项)
    {
        记录字段项 结果;
        auto 位置 = 项.indexOf(":");
        if (位置 < 0)
        {
            结果.名 = 项;
            结果.类型 = 任意类型;
            return 结果;
        }
        结果.名 = 项[0 .. 位置];
        结果.类型 = 项[位置 + 1 .. $];
        return 结果;
    }

    private bool 是记录签名(string 类型)
    {
        return 类型.startsWith("记录{") && 类型.endsWith("}");
    }

    /// 记录类型的赋值规则：具名记录按名称匹配；结构记录按字段名与字段类型匹配。
    private bool 可赋值值(string 目标, string 源)
    {
        目标 = 规范类型名(目标);
        源 = 规范类型名(源);
        if (目标 == 源)
            return true;
        // 细化类型与其基础类型互相兼容：细化值可以交给基础类型，
        // 基础值交给细化类型时由调用方插入校验。
        if (是细化类型名(目标))
            return 可赋值值(细化基础(目标), 源);
        if (是细化类型名(源))
            return 可赋值值(目标, 细化基础(源));
        if (可赋值(目标, 源))
            return true;
        if (目标 == 错误类型 || 源 == 错误类型)
            return 目标 == 源;
        if (是表类型(目标) && 是表类型(源))
        {
            auto 目标元素 = 表元素类型(目标);
            auto 源元素 = 表元素类型(源);
            if (目标元素.length == 0 || 源元素.length == 0)
                return true;
            return 可赋值值(目标元素, 源元素);
        }
        if (目标 == 记录类型 && (是记录类型名(源) || 是记录签名(源)))
            return true;
        记录定义 定义;
        if (符号.取记录(目标, 定义) && 是记录签名(源))
        {
            auto 源字段 = 解析记录签名(源);
            if (源字段.length != 定义.字段名.length)
                return false;
            foreach (i, 字段; 定义.字段名)
            {
                if (源字段[i].名 != 字段)
                    return false;
                if (!可赋值值(定义.字段类型[i], 源字段[i].类型))
                    return false;
            }
            return true;
        }
        if (是记录签名(目标) && 是记录签名(源))
        {
            auto 目标字段 = 解析记录签名(目标);
            auto 源字段 = 解析记录签名(源);
            if (目标字段.length != 源字段.length)
                return false;
            foreach (i, 项; 目标字段)
            {
                if (项.名 != 源字段[i].名)
                    return false;
                if (!可赋值值(项.类型, 源字段[i].类型))
                    return false;
            }
            return true;
        }
        if (目标 == 映射类型 && (是映射类型名(源) || 是映射签名(源)))
            return true;
        if (目标 == 枚举类型 && 是枚举类型名(源))
            return true;
        映射定义 映射;
        if (符号.取映射(目标, 映射) && 是映射签名(源))
        {
            string 源键;
            string 源值;
            if (!解析映射签名(源, 源键, 源值))
                return false;
            return 可赋值值(映射.键类型, 源键) && 可赋值值(映射.值类型, 源值);
        }
        if (是映射签名(目标) && 是映射签名(源))
        {
            string 目标键;
            string 目标值;
            string 源键;
            string 源值;
            if (!解析映射签名(目标, 目标键, 目标值) ||
                !解析映射签名(源, 源键, 源值))
                return false;
            return 可赋值值(目标键, 源键) && 可赋值值(目标值, 源值);
        }
        return false;
    }

    private int 字段索引(记录字段项[] 字段表, string 字段)
    {
        foreach (i, 项; 字段表)
        {
            if (项.名 == 字段)
                return cast(int) i;
        }
        return -1;
    }

    /// 字段名必须是字符串字面量，便于静态确定记录布局。
    private string 字段名字面(ref 节点 n, string 调用)
    {
        if (n.类 != 节点类.字面文)
        {
            类型错误(n, "“" ~ 调用 ~ "”的字段名应为字符串字面量。");
            return "";
        }
        if (n.文.length == 0)
        {
            类型错误(n, "“" ~ 调用 ~ "”的字段名不能是空字符串。");
            return "";
        }
        return n.文;
    }

    private bool 放宽表符号(int 编号)
    {
        if (编号 > 0 && 符号.取(编号).推断 && 是表类型(符号.取(编号).类型))
        {
            符号.设类型(编号, 表类型);
            return true;
        }
        return false;
    }
}
