module 前端.类型.检查;

import std.conv : to;

import 基础.诊断;

import 前端.语法.语法树;
import 语言.内置;
import 语言.类型;

/// 用户函数的参数类型与推断出的返回类型。
private struct 函数签名
{
    string[] 参数类型;
    string 返回类型;
}

/// 对带有类型标注的程序做渐进静态检查。未标注的变量与参数按“任意”处理。
class 类型检查器
{
    private string[string] 全局类型;
    private 函数签名[string] 函数表;
    private string[string][] 局部域;
    private string[] 当前返回类型;

    void 检查(ref 节点 程序)
    {
        收集函数签名(程序);
        收集全局类型(程序);

        // 函数体可以读取全局变量的类型，因此先检查函数。
        foreach (n; 程序.子)
        {
            if (n.类 == 节点类.函数定义)
                检查函数(n);
        }

        // 全局声明与顶层语句在函数返回类型确定之后检查。
        foreach (n; 程序.子)
        {
            if (n.类 == 节点类.声明)
                检查声明(n, true);
        }
        foreach (n; 程序.子)
        {
            if (n.类 == 节点类.函数定义 || n.类 == 节点类.声明)
                continue;
            检查语句(n, true);
        }
    }

    private string 函数标识(const ref 节点 n)
    {
        return n.函数键.length > 0 ? n.函数键 : n.名;
    }

    private void 收集函数签名(ref 节点 程序)
    {
        foreach (n; 程序.子)
        {
            if (n.类 != 节点类.函数定义)
                continue;
            string[] 参数类型;
            foreach (i, p; n.名表)
            {
                string 类型 = i < n.类型表.length && n.类型表[i].length > 0
                    ? n.类型表[i] : 任意类型;
                参数类型 ~= 类型;
            }
            函数表[函数标识(n)] = 函数签名(参数类型, 任意类型);
        }
    }

    private void 收集全局类型(ref 节点 程序)
    {
        foreach (n; 程序.子)
        {
            if (n.类 == 节点类.声明)
                全局类型[n.名] = n.类型.length > 0 ? n.类型 : 任意类型;
        }
    }

    private void 检查函数(ref 节点 n)
    {
        auto 旧返回 = 当前返回类型;
        当前返回类型 = [];
        入域();
        foreach (i, p; n.名表)
        {
            string 类型 = i < n.类型表.length && n.类型表[i].length > 0
                ? n.类型表[i] : 任意类型;
            声明(p, 类型);
        }
        检查块(n.子[0]);
        出域();
        auto 返回 = 汇总返回类型();
        if (auto p = 函数标识(n) in 函数表)
            p.返回类型 = 返回;
        当前返回类型 = 旧返回;
    }

    private string 汇总返回类型()
    {
        if (当前返回类型.length == 0)
            return 空类型;
        string 结果 = 当前返回类型[0];
        foreach (类型; 当前返回类型)
        {
            if (类型 != 结果)
                return 任意类型;
        }
        return 结果;
    }

    private void 检查语句(ref 节点 n, bool 顶层)
    {
        switch (n.类)
        {
            case 节点类.声明:
                检查声明(n, 顶层);
                break;
            case 节点类.赋值:
            {
                auto 目标 = 查类型(n.名);
                auto 源 = 推断(n.子[0]);
                if (!可赋值(目标, 源))
                    类型错误(n, "类型不匹配：变量“" ~ n.名 ~ "”声明为“" ~ 目标 ~
                        "”，却得到“" ~ 源 ~ "”。");
                break;
            }
            case 节点类.输出:
                foreach (a; n.子)
                    推断(a);
                break;
            case 节点类.条件:
                推断(n.子[0]);
                检查块(n.子[1]);
                if (n.子.length > 2)
                    检查块(n.子[2]);
                break;
            case 节点类.当循环:
                推断(n.子[0]);
                检查块(n.子[1]);
                break;
            case 节点类.计数循环:
            {
                auto 起 = 推断(n.子[0]);
                auto 止 = 推断(n.子[1]);
                要求数值(n.子[0], 起, "计数循环的起点");
                要求数值(n.子[1], 止, "计数循环的终点");
                入域();
                声明(n.名, 数类型);
                检查块(n.子[2]);
                出域();
                break;
            }
            case 节点类.遍历循环:
            {
                auto 表 = 推断(n.子[0]);
                要求表(n.子[0], 表, "遍历循环");
                入域();
                声明(n.名, 任意类型);
                检查块(n.子[1]);
                出域();
                break;
            }
            case 节点类.返回:
                当前返回类型 ~= 推断(n.子[0]);
                break;
            case 节点类.跳出:
            case 节点类.继续:
                break;
            case 节点类.注释:
                break;
            case 节点类.表达式语句:
                推断(n.子[0]);
                break;
            case 节点类.函数定义:
                break;
            case 节点类.程序:
            case 节点类.语句组:
                检查块(n);
                break;
            default:
                抛错(n.行, n.列, "内部错误：表达式出现在语句位置。");
        }
    }

    private void 检查声明(ref 节点 n, bool 顶层)
    {
        auto 源 = n.子.length > 0 ? 推断(n.子[0]) : (n.类型 == 表类型 ? 表类型 : 空类型);
        auto 目标 = n.类型.length > 0 ? n.类型 : 任意类型;
        if (n.类型.length > 0 && !可赋值(目标, 源))
            类型错误(n, "类型不匹配：变量“" ~ n.名 ~ "”声明为“" ~ 目标 ~
                "”，却得到“" ~ 源 ~ "”。");
        if (!顶层)
            声明(n.名, 目标);
    }

    private void 检查块(ref 节点 n)
    {
        入域();
        foreach (s; n.子)
            检查语句(s, false);
        出域();
    }

    private string 推断(ref 节点 n)
    {
        switch (n.类)
        {
            case 节点类.字面数:
                return 数类型;
            case 节点类.字面文:
                return 文类型;
            case 节点类.字面真伪:
                return 真伪类型;
            case 节点类.字面空:
                return 空类型;
            case 节点类.名称:
            {
                string 类型;
                if (查类型(n.名, 类型))
                    return 类型;
                if (是内置常量(n.名))
                    return 数类型;
                return 任意类型;
            }
            case 节点类.一元:
            {
                auto 类型 = 推断(n.子[0]);
                if (n.名 == "负")
                {
                    要求数值(n.子[0], 类型, "“负”");
                    return 数类型;
                }
                return 真伪类型;
            }
            case 节点类.二元:
                return 推断二元(n);
            case 节点类.调用:
                return 推断调用(n);
            case 节点类.表字面:
                foreach (a; n.子)
                    推断(a);
                return 表类型;
            default:
                抛错(n.行, n.列, "内部错误：这里应为表达式。");
                return 任意类型;
        }
    }

    private string 推断二元(ref 节点 n)
    {
        auto 左 = 推断(n.子[0]);
        auto 右 = 推断(n.子[1]);
        switch (n.名)
        {
            case "加":
                if (左 == 文类型 || 左 == 表类型 || 右 == 文类型 || 右 == 表类型)
                    return 文类型;
                if (左 == 数类型 && 右 == 数类型)
                    return 数类型;
                if (左 == 任意类型 || 右 == 任意类型)
                    return 任意类型;
                类型错误(n, "类型不匹配：“加”需要两个数，或至少一个文或表，却得到“" ~
                    左 ~ "”和“" ~ 右 ~ "”。");
                return 任意类型;
            case "减":
            case "乘":
            case "除":
            case "余":
            case "幂":
                要求数值(n.子[0], 左, "“" ~ n.名 ~ "”");
                要求数值(n.子[1], 右, "“" ~ n.名 ~ "”");
                return 数类型;
            case "大于":
            case "小于":
            case "大于等于":
            case "小于等于":
                if (!可比较大小(左) || !可比较大小(右))
                    类型错误(n, "类型不匹配：比较大小需要数或文，却得到“" ~ 左 ~
                        "”和“" ~ 右 ~ "”。");
                return 真伪类型;
            case "等于":
            case "不等于":
            case "且":
            case "或":
                return 真伪类型;
            default:
                return 任意类型;
        }
    }

    private string 推断调用(ref 节点 n)
    {
        if (auto p = 函数标识(n) in 函数表)
        {
            auto 签名 = *p;
            检查实参(n, 签名.参数类型, "函数“" ~ n.名 ~ "”");
            return 签名.返回类型;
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
                return 文类型;
            case "数值":
                return 数类型;
            case "类型":
                return 文类型;
            case "项":
                检查内置参数(n, 0, 表类型);
                检查内置参数(n, 1, 数类型);
                return 任意类型;
            case "置项":
                检查内置参数(n, 0, 表类型);
                检查内置参数(n, 1, 数类型);
                return 空类型;
            case "追加":
                检查内置参数(n, 0, 表类型);
                return 表类型;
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
                return 空类型;
            default:
                return 任意类型;
        }
    }

    private void 检查内置参数之一(ref 节点 n, int 序号, string 甲, string 乙)
    {
        if (序号 >= n.子.length)
            return;
        auto 实际 = 推断(n.子[序号]);
        if (实际 == 任意类型 || 实际 == 甲 || 实际 == 乙)
            return;
        类型错误(n.子[序号], "类型不匹配：“" ~ n.名 ~ "”的第 " ~
            to!string(序号 + 1) ~ " 个参数应为“" ~ 甲 ~ "”或“" ~ 乙 ~
            "”，却得到“" ~ 实际 ~ "”。");
    }

    private void 检查内置参数(ref 节点 n, int 序号, string 期望)
    {
        if (序号 >= n.子.length)
            return;
        auto 实际 = 推断(n.子[序号]);
        if (!可赋值(期望, 实际))
            类型错误(n.子[序号], "类型不匹配：“" ~ n.名 ~ "”的第 " ~
                to!string(序号 + 1) ~ " 个参数应为“" ~ 期望 ~
                "”，却得到“" ~ 实际 ~ "”。");
    }

    private void 检查实参(ref 节点 n, string[] 参数类型, string 描述)
    {
        foreach (i, a; n.子)
        {
            if (i >= 参数类型.length)
                break;
            auto 实际 = 推断(a);
            if (!可赋值(参数类型[i], 实际))
                类型错误(a, "类型不匹配：" ~ 描述 ~ "的第 " ~ to!string(i + 1) ~
                    " 个参数应为“" ~ 参数类型[i] ~ "”，却得到“" ~ 实际 ~ "”。");
        }
    }

    private void 要求数值(ref 节点 n, string 类型, string 描述)
    {
        if (!是数值类型(类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~ "需要数，却得到“" ~ 类型 ~ "”。");
    }

    private void 要求表(ref 节点 n, string 类型, string 描述)
    {
        if (!(类型 == 表类型 || 类型 == 任意类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~ "需要表，却得到“" ~ 类型 ~ "”。");
    }

    private void 类型错误(ref 节点 n, string 消息)
    {
        抛错(n.行, n.列, 消息);
    }

    private void 入域()
    {
        string[string] 域;
        局部域 ~= 域;
    }

    private void 出域()
    {
        局部域 = 局部域[0 .. $ - 1];
    }

    private void 声明(string 名, string 类型)
    {
        if (局部域.length == 0)
            return;
        局部域[$ - 1][名] = 类型;
    }

    private string 查类型(string 名)
    {
        string 类型;
        return 查类型(名, 类型) ? 类型 : 任意类型;
    }

    private bool 查类型(string 名, out string 类型)
    {
        foreach_reverse (域; 局部域)
        {
            if (名 in 域)
            {
                类型 = 域[名];
                return true;
            }
        }
        if (名 in 全局类型)
        {
            类型 = 全局类型[名];
            return true;
        }
        return false;
    }
}

/// 对完整语法树执行渐进类型检查。
void 检查类型(ref 节点 程序)
{
    auto 检查器 = new 类型检查器;
    检查器.检查(程序);
}
