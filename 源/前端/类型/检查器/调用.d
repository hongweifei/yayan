module 前端.类型.检查器.调用;

import std.conv : to;

import 前端.语法.语法树;
import 语言.类型;

/// 函数调用、内置函数分派与实参检查。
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
            检查实参(n, 签名.参数类型, "函数“" ~ n.名 ~ "”");
            return 签名.返回类型.length > 0 ? 签名.返回类型 : 任意类型;
        }
        return 推断内置调用(n);
    }

    private string 推断内置调用(ref 节点 n)
    {
        switch (n.名)
        {
            case "长度":
                检查内置参数之一(n, 0, 文类型, 表类型);
                return 数类型;
            case "文本":
                if (n.子.length > 0)
                    尝试推断(n.子[0]);
                return 文类型;
            case "数值":
                if (n.子.length > 0)
                    尝试推断(n.子[0]);
                return 数类型;
            case "整数":
                检查内置参数(n, 0, 数类型);
                return 整数类型;
            case "长整数":
                if (n.子.length > 0)
                {
                    auto 实际 = 尝试推断(n.子[0]);
                    if (实际 != 任意类型 && 实际 != 数类型 &&
                        实际 != 整数类型 && 实际 != 长整数类型 &&
                        实际 != 字节类型 && 实际 != 地址类型)
                        类型错误(n.子[0], "类型不匹配：“长整数”需要数、整数、长整数、地址或字节，却得到“" ~
                            实际 ~ "”。");
                }
                return 长整数类型;
            case "地址":
                if (n.子.length > 0)
                {
                    auto 实际 = 尝试推断(n.子[0]);
                    if (实际 != 任意类型 && 实际 != 整数类型 &&
                        实际 != 长整数类型 && 实际 != 地址类型 &&
                        实际 != 字节类型)
                        类型错误(n.子[0], "类型不匹配：“地址”需要整数、长整数、地址或字节，却得到“" ~
                            实际 ~ "”。");
                }
                return 地址类型;
            case "字节":
                检查内置参数(n, 0, 数类型);
                return 字节类型;
            case "类型":
                if (n.子.length > 0)
                    尝试推断(n.子[0]);
                return 文类型;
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
            case "映射长度":
                return 推断映射长度(n);
            case "映射键":
                return 推断映射键值(n, true);
            case "映射值":
                return 推断映射键值(n, false);
            case "枚举名":
                return 推断枚举内建(n, "枚举名", 文类型);
            case "枚举序":
                return 推断枚举内建(n, "枚举序", 数类型);
            case "项":
            {
                if (n.子.length == 0)
                    return 任意类型;
                auto 表 = 尝试推断(n.子[0]);
                要求表(n.子[0], 表, "“项”");
                检查内置参数(n, 1, 数类型);
                auto 元素 = 表元素类型(表);
                return 元素.length > 0 ? 元素 : 任意类型;
            }
            case "置项":
            {
                if (n.子.length == 0)
                    return 空类型;
                auto 表 = 尝试推断(n.子[0]);
                要求表(n.子[0], 表, "“置项”");
                检查内置参数(n, 1, 数类型);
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
            case "追加":
            {
                if (n.子.length == 0)
                    return 表类型;
                auto 表 = 尝试推断(n.子[0]);
                要求表(n.子[0], 表, "“追加”");
                string 实际;
                if (n.子.length > 1)
                {
                    auto 元素 = 表元素类型(表);
                    if (元素.length > 0)
                        准备值(n.子[1], 元素);
                    实际 = 尝试推断(n.子[1]);
                    if (元素.length > 0 && !可赋值值(元素, 实际))
                    {
                        if (!放宽表符号(n.子[0].符号))
                            类型错误(n.子[1], "类型不匹配：“追加”的第 2 个参数应为“" ~
                                元素 ~ "”，却得到“" ~ 实际 ~ "”。");
                        return 表类型;
                    }
                }
                if (表 == 表类型 && 实际.length > 0)
                    return 带元素表类型(实际);
                return 表;
            }
            case "开方":
            case "绝对值":
            case "向下取整":
            case "向上取整":
            case "四舍五入":
            case "正弦":
            case "余弦":
            case "正切":
                检查内置参数(n, 0, 数类型);
                return 数类型;
            case "最大值":
            case "最小值":
                检查内置参数(n, 0, 数类型);
                检查内置参数(n, 1, 数类型);
                return 数类型;
            case "输入":
                return 文类型;
            case "随机数":
                return 数类型;
            case "断言":
                if (n.子.length > 0)
                    尝试推断(n.子[0]);
                return 空类型;
            case "读内存字节":
                检查内存地址参数(n, 0);
                return 字节类型;
            case "写内存字节":
                检查内存地址参数(n, 0);
                检查内存值参数(n, 1, 字节类型);
                return 空类型;
            case "读内存半字":
                检查内存地址参数(n, 0);
                return 整数类型;
            case "写内存半字":
                检查内存地址参数(n, 0);
                检查内存值参数(n, 1, 整数类型);
                return 空类型;
            case "读内存双字":
                检查内存地址参数(n, 0);
                return 整数类型;
            case "写内存双字":
                检查内存地址参数(n, 0);
                检查内存值参数(n, 1, 整数类型);
                return 空类型;
            case "读内存长字":
                检查内存地址参数(n, 0);
                return 长整数类型;
            case "写内存长字":
                检查内存地址参数(n, 0);
                检查内存值参数(n, 1, 长整数类型);
                return 空类型;
            case "读端口字节":
                检查内存值参数(n, 0, 整数类型);
                return 字节类型;
            case "写端口字节":
                检查内存值参数(n, 0, 整数类型);
                检查内存值参数(n, 1, 字节类型);
                return 空类型;
            case "读端口双字":
                检查内存值参数(n, 0, 整数类型);
                return 整数类型;
            case "写端口双字":
                检查内存值参数(n, 0, 整数类型);
                检查内存值参数(n, 1, 整数类型);
                return 空类型;
            case "内存屏障":
                return 空类型;
            default:
                foreach (i; 0 .. n.子.length)
                    尝试推断(n.子[i]);
                return 任意类型;
        }
    }

    private string 推断枚举内建(ref 节点 n, string 调用, string 返回类型)
    {
        if (n.子.length != 1)
        {
            类型错误(n, "“" ~ 调用 ~ "”需要一个枚举参数。");
            return 返回类型;
        }
        auto 类型 = 尝试推断(n.子[0]);
        if (类型 != 任意类型 && !是枚举类型名(类型))
            类型错误(n.子[0], "类型不匹配：“" ~ 调用 ~ "”需要枚举，却得到“" ~
                类型 ~ "”。");
        return 返回类型;
    }

    private void 检查内置参数之一(ref 节点 n, int 序号, string 甲, string 乙)
    {
        if (序号 >= n.子.length)
            return;
        auto 实际 = 尝试推断(n.子[序号]);
        if (实际 == 任意类型 || 可赋值值(甲, 实际) || 可赋值值(乙, 实际))
            return;
        类型错误(n.子[序号], "类型不匹配：“" ~ n.名 ~ "”的第 " ~
            to!string(序号 + 1) ~ " 个参数应为“" ~ 甲 ~ "”或“" ~ 乙 ~
            "”，却得到“" ~ 实际 ~ "”。");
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
        foreach (i; 0 .. n.子.length)
        {
            if (i >= 参数类型.length)
                break;
            准备值(n.子[i], 参数类型[i]);
            auto 实际 = 尝试推断(n.子[i]);
            if (!可赋值值(参数类型[i], 实际))
                类型错误(n.子[i], "类型不匹配：" ~ 描述 ~ "的第 " ~ to!string(i + 1) ~
                    " 个参数应为“" ~ 参数类型[i] ~ "”，却得到“" ~ 实际 ~ "”。");
        }
    }

    private void 检查内存地址参数(ref 节点 n, int 序号)
    {
        if (序号 >= n.子.length)
            return;
        准备值(n.子[序号], 地址类型);
        auto 实际 = 尝试推断(n.子[序号]);
        if (实际 != 地址类型 && 实际 != 任意类型)
            类型错误(n.子[序号], "类型不匹配：“" ~ n.名 ~
                "”的第 " ~ to!string(序号 + 1) ~ " 个参数应为“地址”，却得到“" ~
                实际 ~ "”。");
    }

    private void 检查内存值参数(ref 节点 n, int 序号, string 期望)
    {
        if (序号 >= n.子.length)
            return;
        准备值(n.子[序号], 期望);
        auto 实际 = 尝试推断(n.子[序号]);
        if (!可赋值值(期望, 实际))
            类型错误(n.子[序号], "类型不匹配：“" ~ n.名 ~
                "”的第 " ~ to!string(序号 + 1) ~ " 个参数应为“" ~ 期望 ~
                "”，却得到“" ~ 实际 ~ "”。");
    }

    private void 要求数值(ref 节点 n, string 类型, string 描述)
    {
        if (!是数值类型(类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~
                "需要数、整数、长整数或字节，却得到“" ~ 类型 ~ "”。");
    }

    private void 要求整数(ref 节点 n, string 类型, string 描述)
    {
        if (!(是整数或字节(类型) || 类型 == 任意类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~
                "需要整数、长整数、地址或字节，却得到“" ~ 类型 ~ "”。");
    }

    private void 要求表(ref 节点 n, string 类型, string 描述)
    {
        if (!(是表类型(类型) || 类型 == 任意类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~ "需要表，却得到“" ~ 类型 ~ "”。");
    }
}
