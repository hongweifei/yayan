module 前端.类型.检查;

import std.conv : to;

import 基础.诊断;

import 前端.语法.语法树;
import 前端.语法.节点访问者 : 节点访问者, 接受;
import 前端.语义.符号表 : 符号表;
import 语言.内置;
import 语言.类型;

/// 对带有类型标注的程序做渐进静态检查。名称与作用域由语法分析登记，
/// 本检查器只读取符号编号并填写推断出的类型。
class 类型检查器 : 节点访问者
{
    private 符号表 符号;
    private string[] 当前返回类型;
    private string 推断结果;

    this(符号表 符号)
    {
        this.符号 = 符号;
    }

    void 检查(ref 节点 程序)
    {
        收集函数签名(程序);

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
                检查声明(n);
        }
        foreach (n; 程序.子)
        {
            if (n.类 == 节点类.函数定义 || n.类 == 节点类.声明)
                continue;
            检查语句(n);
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
                string 类型;
                if (i < n.参数符号.length && n.参数符号[i] > 0)
                    类型 = 符号.取(n.参数符号[i]).类型;
                if (类型.length == 0 && i < n.类型表.length)
                    类型 = n.类型表[i];
                if (类型.length == 0)
                    类型 = 任意类型;
                参数类型 ~= 类型;
            }
            auto 编号 = n.符号;
            if (编号 > 0)
            {
                符号.取(编号).参数类型 = 参数类型;
                符号.取(编号).返回类型 = 任意类型;
            }
        }
    }

    private void 检查函数(ref 节点 n)
    {
        auto 旧返回 = 当前返回类型;
        当前返回类型 = [];
        检查块(n.子[0]);
        auto 返回 = 汇总返回类型();
        if (n.符号 > 0)
            符号.取(n.符号).返回类型 = 返回;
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

    private void 检查语句(ref 节点 n)
    {
        接受(n, this);
    }

    void 访问程序(ref 节点 n)
    {
        检查块(n);
    }

    void 访问语句组(ref 节点 n)
    {
        检查块(n);
    }

    void 访问声明(ref 节点 n)
    {
        检查声明(n);
    }

    void 访问赋值(ref 节点 n)
    {
        string 目标 = n.符号 > 0 ? 符号.取(n.符号).类型 : 任意类型;
        if (目标.length == 0)
            目标 = 任意类型;
        auto 源 = 推断(n.子[0]);
        if (!可赋值(目标, 源))
        {
            if (是表类型(目标) && 是表类型(源) && 放宽表符号(n.符号))
                return;
            类型错误(n, "类型不匹配：变量“" ~ n.名 ~ "”声明为“" ~ 目标 ~
                "”，却得到“" ~ 源 ~ "”。");
        }
    }

    void 访问输出(ref 节点 n)
    {
        foreach (a; n.子)
            推断(a);
    }

    void 访问条件(ref 节点 n)
    {
        推断(n.子[0]);
        检查块(n.子[1]);
        if (n.子.length > 2)
            检查块(n.子[2]);
    }

    void 访问当循环(ref 节点 n)
    {
        推断(n.子[0]);
        检查块(n.子[1]);
    }

    void 访问计数循环(ref 节点 n)
    {
        auto 起 = 推断(n.子[0]);
        auto 止 = 推断(n.子[1]);
        要求数值(n.子[0], 起, "计数循环的起点");
        要求数值(n.子[1], 止, "计数循环的终点");
        检查块(n.子[2]);
    }

    void 访问遍历循环(ref 节点 n)
    {
        auto 表 = 推断(n.子[0]);
        要求表(n.子[0], 表, "遍历循环");
        auto 元素 = 表元素类型(表);
        if (n.符号 > 0 && 元素.length > 0)
            符号.设类型(n.符号, 元素);
        检查块(n.子[1]);
    }

    void 访问函数定义(ref 节点 n)
    {
    }

    void 访问返回(ref 节点 n)
    {
        当前返回类型 ~= 推断(n.子[0]);
    }

    void 访问跳出(ref 节点 n)
    {
    }

    void 访问继续(ref 节点 n)
    {
    }

    void 访问注释(ref 节点 n)
    {
    }

    void 访问表达式语句(ref 节点 n)
    {
        推断(n.子[0]);
    }

    private void 检查声明(ref 节点 n)
    {
        auto 源 = n.子.length > 0 ? 推断(n.子[0]) : (是表类型(n.类型) ? n.类型 : 空类型);
        auto 目标 = n.类型.length > 0 ? n.类型 : 任意类型;
        if (n.类型.length > 0 && !可赋值(目标, 源))
            类型错误(n, "类型不匹配：变量“" ~ n.名 ~ "”声明为“" ~ 目标 ~
                "”，却得到“" ~ 源 ~ "”。");
        if (n.类型.length > 0 && 是表类型(n.类型) && n.子.length > 0
            && n.子[0].类 == 节点类.表字面)
            检查表字面量元素(n.子[0], n.类型);
        if (n.符号 > 0)
        {
            if (n.类型.length > 0)
                符号.设类型(n.符号, n.类型);
            else if (是表类型(源) && 表元素类型(源).length > 0)
            {
                符号.设类型(n.符号, 源);
                符号.取(n.符号).推断 = true;
            }
        }
    }

    /// 显式表元素标注对字面量的每个元素逐项检查，异质字面量不能靠
    /// 普通表类型绕过标注。
    private void 检查表字面量元素(ref 节点 值, string 标注)
    {
        auto 元素 = 表元素类型(标注);
        if (元素.length == 0)
            return;
        foreach (项; 值.子)
        {
            auto 实际 = 推断(项);
            if (!可赋值(元素, 实际))
                类型错误(项, "类型不匹配：表元素应为“" ~ 元素 ~
                    "”，却得到“" ~ 实际 ~ "”。");
        }
    }

    private void 检查块(ref 节点 n)
    {
        foreach (s; n.子)
            检查语句(s);
    }

    private string 推断(ref 节点 n)
    {
        推断结果 = "";
        接受(n, this);
        return 推断结果;
    }

    void 访问字面数(ref 节点 n)
    {
        推断结果 = 数类型;
    }

    void 访问字面文(ref 节点 n)
    {
        推断结果 = 文类型;
    }

    void 访问字面真伪(ref 节点 n)
    {
        推断结果 = 真伪类型;
    }

    void 访问字面空(ref 节点 n)
    {
        推断结果 = 空类型;
    }

    void 访问名称(ref 节点 n)
    {
        if (n.符号 > 0)
        {
            auto 类型 = 符号.取(n.符号).类型;
            推断结果 = 类型.length > 0 ? 类型 : 任意类型;
            return;
        }
        if (是内置常量(n.名))
        {
            推断结果 = 数类型;
            return;
        }
        抛错(n.行, n.列, "未定义的名称“" ~ n.名 ~ "”。", "Y3002");
    }

    void 访问一元(ref 节点 n)
    {
        auto 类型 = 推断(n.子[0]);
        if (n.名 == "负")
        {
            要求数值(n.子[0], 类型, "“负”");
            推断结果 = 数类型;
            return;
        }
        推断结果 = 真伪类型;
    }

    void 访问二元(ref 节点 n)
    {
        推断结果 = 推断二元(n);
    }

    void 访问调用(ref 节点 n)
    {
        推断结果 = 推断调用(n);
    }

    void 访问表字面(ref 节点 n)
    {
        string 元素类型;
        bool 一致 = true;
        foreach (i, a; n.子)
        {
            auto 类型 = 推断(a);
            if (i == 0)
                元素类型 = 类型;
            else if (类型 != 元素类型)
                一致 = false;
        }
        推断结果 = n.子.length > 0 && 一致 ? 带元素表类型(元素类型) : 表类型;
    }

    private string 推断二元(ref 节点 n)
    {
        auto 左 = 推断(n.子[0]);
        auto 右 = 推断(n.子[1]);
        switch (n.名)
        {
            case "加":
                if (是表类型(左) || 是表类型(右) || 左 == 文类型 || 右 == 文类型)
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
                return 文类型;
            case "数值":
                return 数类型;
            case "类型":
                return 文类型;
            case "项":
            {
                if (n.子.length == 0)
                    return 任意类型;
                auto 表 = 推断(n.子[0]);
                要求表(n.子[0], 表, "“项”");
                检查内置参数(n, 1, 数类型);
                auto 元素 = 表元素类型(表);
                return 元素.length > 0 ? 元素 : 任意类型;
            }
            case "置项":
            {
                if (n.子.length == 0)
                    return 空类型;
                auto 表 = 推断(n.子[0]);
                要求表(n.子[0], 表, "“置项”");
                检查内置参数(n, 1, 数类型);
                if (n.子.length > 2)
                {
                    auto 实际 = 推断(n.子[2]);
                    auto 元素 = 表元素类型(表);
                    if (元素.length > 0 && !可赋值(元素, 实际))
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
                auto 表 = 推断(n.子[0]);
                要求表(n.子[0], 表, "“追加”");
                string 实际;
                if (n.子.length > 1)
                {
                    实际 = 推断(n.子[1]);
                    auto 元素 = 表元素类型(表);
                    if (元素.length > 0 && !可赋值(元素, 实际))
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
        if (实际 == 任意类型 || 可赋值(甲, 实际) || 可赋值(乙, 实际))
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
        if (!(是表类型(类型) || 类型 == 任意类型))
            类型错误(n, "类型不匹配：" ~ 描述 ~ "需要表，却得到“" ~ 类型 ~ "”。");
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

    private void 类型错误(ref 节点 n, string 消息)
    {
        抛错(n.行, n.列, 消息, "Y3001");
    }
}

/// 对完整语法树执行渐进类型检查。
void 检查类型(ref 节点 程序, 符号表 符号)
{
    auto 检查器 = new 类型检查器(符号);
    检查器.检查(程序);
}
