module 前端.类型.检查器.调用;

import std.conv : to;

import 语言.语法树;
import 语言.类型;
import 语言.内置 : 查找简单内置, 简单内置;

/// 函数调用、内置函数分派、实参检查与可失败调用约束。
mixin template 调用检查()
{
    private string 推断调用(ref 节点 n)
    {
        if (n.名称已诊断)
        {
            foreach (i; 0 .. n.子.length)
                尝试推断(n.子[i]);
            return 任意类型;
        }
        auto 编号 = 符号.函数(函数标识(n));
        if (编号 > 0)
        {
            auto 签名 = 符号.取(编号);
            if (签名.可失败)
            {
                if (当前函数 !is null)
                    当前函数.禁止尾调用 = true;
                if (!当前可失败 && 尝试深度 == 0)
                    类型错误(n, "函数“" ~ n.名 ~ "”可能失败，请在可能失败的函数中调用，或放入“尝试执行”块中。");
            }
            检查实参(n, 签名.参数类型, "函数“" ~ n.名 ~ "”");
            auto 返回 = 规范类型名(签名.返回类型);
            return 返回.length > 0 ? 返回 : 任意类型;
        }
        return 推断内置调用(n);
    }

    private string 推断内置调用(ref 节点 n)
    {
        if (auto 元 = 查找简单内置(n.名))
            return 推断简单内置(n, *元);
        switch (n.名)
        {
            case "长度":
                return 推断长度(n);
            case "取字段":
                return 推断取字段(n);
            case "置字段":
                return 推断置字段(n);
            case "取映射":
                return 推断取映射(n);
            case "置映射":
                return 推断置映射(n);
            case "映射含键":
                return 推断映射含键(n);
            case "映射键":
                return 推断映射键值(n, true);
            case "映射值":
                return 推断映射键值(n, false);
            case "枚举名":
                return 推断枚举内建(n, "枚举名", 文本类型);
            case "枚举序":
                return 推断枚举内建(n, "枚举序", 数值类型);
            case "项":
            {
                if (n.子.length == 0)
                    return 任意类型;
                auto 表 = 解开细化类型(尝试推断(n.子[0]));
                要求表(n.子[0], 表, "“项”");
                if (n.子.length > 1)
                    检查索引参数(n, 1);
                auto 元素 = 表元素类型(表);
                return 元素.length > 0 ? 元素 : 任意类型;
            }
            case "置项":
            {
                if (n.子.length == 0)
                    return 空类型;
                auto 表 = 尝试推断(n.子[0]);
                要求表(n.子[0], 表, "“置项”");
                if (n.子.length > 1)
                    检查索引参数(n, 1);
                if (n.子.length > 2)
                {
                    auto 元素 = 表元素类型(表);
                    if (元素.length > 0)
                        准备值(n.子[2], 元素);
                    auto 实际 = 尝试推断(n.子[2]);
                    if (元素.length > 0 && !可赋值值(元素, 实际))
                    {
                        if (!放宽表符号(n.子[0].符号))
                            类型错误(n.子[2], "类型不匹配：“置项”的第 3 个参数应为“" ~
                                元素 ~ "”，却得到“" ~ 实际 ~ "”。");
                    }
                }
                return 空类型;
            }
            case "断言":
                if (n.子.length != 1)
                    类型错误(n, "“断言”需要一个条件参数。");
                else
                    尝试推断(n.子[0]);
                return 空类型;
            default:
                foreach (i; 0 .. n.子.length)
                    尝试推断(n.子[i]);
                return 任意类型;
        }
    }

    private string 推断简单内置(ref 节点 n, const ref 简单内置 元)
    {
        if (元.可失败)
        {
            if (当前函数 !is null)
                当前函数.禁止尾调用 = true;
            if (!当前可失败 && 尝试深度 == 0)
                类型错误(n, "内置函数“" ~ n.名 ~ "”可能失败，请在可能失败的函数中调用，或放入“尝试执行”块中。");
        }
        if (n.子.length != 元.参数.length)
            类型错误(n, "“" ~ n.名 ~ "”需要 " ~ to!string(元.参数.length) ~
                " 个参数，却得到 " ~ to!string(n.子.length) ~ " 个。");
        foreach (i, 约束; 元.参数)
        {
            if (i >= n.子.length)
                break;
            if (约束.类型.length == 0)
            {
                尝试推断(n.子[i]);
                continue;
            }
            if (约束.类型.length == 1)
            {
                auto 期望 = 规范类型名(约束.类型[0]);
                if (约束.预先准备)
                    准备值(n.子[i], 期望);
                auto 实际 = 尝试推断(n.子[i]);
                if (!可赋值值(期望, 实际))
                    类型错误(n.子[i], "类型不匹配：“" ~ n.名 ~ "”的第 " ~
                        to!string(i + 1) ~ " 个参数应为“" ~ 期望 ~
                        "”，却得到“" ~ 实际 ~ "”。");
                continue;
            }
            auto 实际 = 尝试推断(n.子[i]);
            bool 允许 = 实际 == 任意类型;
            foreach (候选; 约束.类型)
            {
                auto 规范候选 = 规范类型名(候选);
                if (约束.按可赋值 ? 可赋值(规范候选, 实际) : 实际 == 规范候选)
                {
                    允许 = true;
                    break;
                }
            }
            if (!允许)
                类型错误(n.子[i], "类型不匹配：“" ~ n.名 ~ "”需要" ~
                    类型列表(约束.类型) ~ "，却得到“" ~ 实际 ~ "”。");
        }
        return 规范类型名(元.结果类型);
    }

    private string 类型列表(const string[] 类型表)
    {
        string 结果;
        foreach (i, 类型; 类型表)
        {
            if (i > 0)
                结果 ~= i + 1 == 类型表.length ? "或" : "、";
            结果 ~= 规范类型名(类型);
        }
        return 结果;
    }

    private string 推断长度(ref 节点 n)
    {
        if (n.子.length != 1)
            类型错误(n, "“长度”需要一个参数。");
        else
        {
            auto 实际 = 尝试推断(n.子[0]);
            if (实际 != 任意类型 &&
                !可赋值值(文本类型, 实际) &&
                !可赋值值(表类型, 实际) &&
                !可赋值值(映射类型, 实际))
                类型错误(n.子[0], "类型不匹配：“长度”的第 1 个参数应为“文本”、“表”或“映射”，却得到“" ~
                    实际 ~ "”。");
        }
        return 数值类型;
    }

    private string 推断枚举内建(ref 节点 n, string 调用, string 返回类型)
    {
        if (n.子.length != 1)
        {
            类型错误(n, "“" ~ 调用 ~ "”需要一个枚举参数。");
            return 返回类型;
        }
        auto 类型 = 解开细化类型(尝试推断(n.子[0]));
        if (类型 != 任意类型 && !是枚举类型名(类型))
            类型错误(n.子[0], "类型不匹配：“" ~ 调用 ~ "”需要枚举，却得到“" ~
                类型 ~ "”。");
        return 返回类型;
    }

    private void 检查索引参数(ref 节点 n, int 序号)
    {
        if (序号 >= n.子.length)
            return;
        auto 实际 = 尝试推断(n.子[序号]);
        if (!(是数值值类型(实际) || 实际 == 任意类型))
            类型错误(n.子[序号], "类型不匹配：“" ~ n.名 ~ "”的第 " ~
                to!string(序号 + 1) ~ " 个参数应为数值或定宽整数，却得到“" ~ 实际 ~ "”。");
    }

    private void 检查内置参数(ref 节点 n, int 序号, string 期望)
    {
        if (序号 >= n.子.length)
            return;
        auto 实际 = 尝试推断(n.子[序号]);
        if (!可赋值值(期望, 实际))
            类型错误(n.子[序号], "类型不匹配：“" ~ n.名 ~ "”的第 " ~
                to!string(序号 + 1) ~ " 个参数应为“" ~ 期望 ~
                "”，却得到“" ~ 实际 ~ "”。");
    }

    private void 检查实参(ref 节点 n, string[] 参数类型, string 描述)
    {
        if (n.子.length != 参数类型.length)
        {
            // 用户函数参数个数在语法阶段已经检查，这里仍检查内置或占位调用。
            if (n.函数键.length > 0)
                return;
        }
        foreach (i; 0 .. n.子.length)
        {
            if (i >= 参数类型.length)
                break;
            auto 期望 = 规范类型名(参数类型[i]);
            准备值(n.子[i], 期望);
            auto 实际 = 尝试推断(n.子[i]);
            if (!可赋值值(期望, 实际))
                类型错误(n.子[i], "类型不匹配：" ~ 描述 ~ "的第 " ~ to!string(i + 1) ~
                    " 个参数应为“" ~ 期望 ~ "”，却得到“" ~ 实际 ~ "”。");
            if (期望 != 实际)
                细化把关(n.子[i], 期望);
        }
    }

    private void 要求数值(ref 节点 n, string 类型, string 描述)
    {
        if (!是数值值类型(类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~
                "需要数值或定宽整数，却得到“" ~ 类型 ~ "”。");
    }

    private void 要求整数(ref 节点 n, string 类型, string 描述)
    {
        if (!(是整数或字节(类型) || 类型 == 任意类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~
                "需要定宽整数，却得到“" ~ 类型 ~ "”。");
    }

    private void 要求表(ref 节点 n, string 类型, string 描述)
    {
        类型 = 解开细化类型(类型);
        if (!(是表类型(类型) || 类型 == 任意类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~ "需要表，却得到“" ~ 类型 ~ "”。");
    }
}
