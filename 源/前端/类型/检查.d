module 前端.类型.检查;

import std.conv : to;
import std.array : appender;
import std.string : split, indexOf;
import std.algorithm.searching : startsWith, endsWith;

import 基础.诊断;

import 前端.语法.语法树;
import 前端.语法.节点访问者 : 节点访问者, 接受;
import 前端.语义.符号表 : 符号表, 记录定义, 映射定义;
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

        foreach (定义; 符号.全部记录())
            检查记录定义(定义);
        foreach (定义; 符号.全部映射())
            检查映射定义(定义);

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
            if (n.类 == 节点类.函数定义 || n.类 == 节点类.声明 || n.类 == 节点类.记录定义)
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
                else if (!已知类型(类型))
                    类型错误(n, "函数“" ~ n.名 ~ "”的参数“" ~ p ~
                        "”使用了未知类型“" ~ 类型 ~ "”。");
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
        准备值(n.子[0], 目标);
        auto 源 = 推断(n.子[0]);
        if (!可赋值值(目标, 源))
        {
            if (是表类型(目标) && 是表类型(源) && 放宽表符号(n.符号))
                return;
            类型错误(n, "类型不匹配：变量“" ~ n.名 ~ "”声明为“" ~ 目标 ~
                "”，却得到“" ~ 源 ~ "”。");
        }
    }

    void 访问输出(ref 节点 n)
    {
        foreach (i; 0 .. n.子.length)
            推断(n.子[i]);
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
        if (n.类型.length > 0 && !已知类型(n.类型))
            类型错误(n, "未知类型“" ~ n.类型 ~ "”。");
        if (n.子.length > 0 && n.类型.length > 0)
            准备值(n.子[0], n.类型);
        auto 源 = n.子.length > 0 ? 推断(n.子[0]) : (是表类型(n.类型) ? n.类型 : 空类型);
        auto 目标 = n.类型.length > 0 ? n.类型 : 任意类型;
        if (n.类型.length > 0 && !可赋值值(目标, 源))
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
            else if (是记录签名(源))
            {
                符号.设类型(n.符号, 源);
                符号.取(n.符号).推断 = true;
            }
            else if (是映射签名(源))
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
        foreach (i; 0 .. 值.子.length)
        {
            准备值(值.子[i], 元素);
            auto 实际 = 推断(值.子[i]);
            if (!可赋值值(元素, 实际))
                类型错误(值.子[i], "类型不匹配：表元素应为“" ~ 元素 ~
                    "”，却得到“" ~ 实际 ~ "”。");
        }
    }

    private void 检查记录定义(记录定义 定义)
    {
        foreach (i, 字段; 定义.字段名)
        {
            auto 类型 = 定义.字段类型[i];
            if (!已知类型(类型))
                抛错(定义.行, 定义.列, "记录“" ~ 定义.名 ~ "”的字段“" ~ 字段 ~
                    "”使用了未知类型“" ~ 类型 ~ "”。", "Y3001");
        }
    }

    private void 检查映射定义(映射定义 定义)
    {
        if (!已知类型(定义.键类型))
            抛错(定义.行, 定义.列, "映射“" ~ 定义.名 ~ "”的键类型使用了未知类型“" ~
                定义.键类型 ~ "”。", "Y3001");
        else if (定义.键类型 != 数类型 && 定义.键类型 != 文类型 &&
                 定义.键类型 != 任意类型)
            抛错(定义.行, 定义.列, "映射“" ~ 定义.名 ~ "”的键类型应为数、文或任意。", "Y3001");
        if (!已知类型(定义.值类型))
            抛错(定义.行, 定义.列, "映射“" ~ 定义.名 ~ "”的值类型使用了未知类型“" ~
                定义.值类型 ~ "”。", "Y3001");
    }

    /// 按目标记录类型校验记录字面量，字段顺序可以不同，字段集合必须一致。
    private void 检查记录字面量(ref 节点 值, string 记录名)
    {
        记录定义 定义;
        if (!符号.取记录(记录名, 定义))
        {
            类型错误(值, "未知记录类型“" ~ 记录名 ~ "”。");
            return;
        }
        if (值.名表.length != 定义.字段名.length)
            类型错误(值, "记录“" ~ 记录名 ~ "”需要 " ~
                to!string(定义.字段名.length) ~ " 个字段，却得到 " ~
                to!string(值.名表.length) ~ " 个。");
        bool[string] 已见;
        foreach (字段; 值.名表)
        {
            if (字段 in 已见)
                类型错误(值, "记录“" ~ 记录名 ~ "”的字段“" ~ 字段 ~ "”重复定义。");
            已见[字段] = true;
            if (字段索引(定义, 字段) < 0)
                类型错误(值, "记录“" ~ 记录名 ~ "”没有字段“" ~ 字段 ~ "”。");
        }
        // 记录值在运行时按定义顺序存放，字面量的书写顺序可以不同。
        节点[] 重排;
        foreach (字段; 定义.字段名)
        {
            auto 位置 = 字段索引(值, 字段);
            if (位置 >= 0)
                重排 ~= 值.子[位置];
        }
        if (重排.length == 定义.字段名.length)
        {
            值.子 = 重排;
            值.名表 = 定义.字段名.dup;
        }
        foreach (i, 字段; 定义.字段名)
        {
            auto 位置 = 字段索引(值, 字段);
            if (位置 < 0)
            {
                类型错误(值, "记录“" ~ 记录名 ~ "”缺少字段“" ~ 字段 ~ "”。");
                continue;
            }
            准备值(值.子[位置], 定义.字段类型[i]);
            if (是表类型(定义.字段类型[i]) && 值.子[位置].类 == 节点类.表字面)
                检查表字面量元素(值.子[位置], 定义.字段类型[i]);
            auto 实际 = 推断(值.子[位置]);
            if (!可赋值值(定义.字段类型[i], 实际))
                类型错误(值.子[位置], "类型不匹配：记录“" ~ 记录名 ~ "”的字段“" ~
                    字段 ~ "”应为“" ~ 定义.字段类型[i] ~ "”，却得到“" ~ 实际 ~ "”。");
        }
        值.类型 = 记录名;
    }

    /// 按目标映射类型校验映射字面量的键值对。
    private void 检查映射字面(ref 节点 值, string 映射名)
    {
        映射定义 定义;
        if (!符号.取映射(映射名, 定义))
        {
            类型错误(值, "未知映射类型“" ~ 映射名 ~ "”。");
            return;
        }
        if (值.子.length % 2 != 0)
        {
            类型错误(值, "映射字面量的键值对不完整。");
            return;
        }
        for (size_t i = 0; i < 值.子.length; i += 2)
        {
            准备值(值.子[i], 定义.键类型);
            auto 键类型 = 推断(值.子[i]);
            if (!可赋值值(定义.键类型, 键类型))
                类型错误(值.子[i], "类型不匹配：映射“" ~ 映射名 ~ "”的键应为“" ~
                    定义.键类型 ~ "”，却得到“" ~ 键类型 ~ "”。");

            准备值(值.子[i + 1], 定义.值类型);
            auto 值类型 = 推断(值.子[i + 1]);
            if (!可赋值值(定义.值类型, 值类型))
                类型错误(值.子[i + 1], "类型不匹配：映射“" ~ 映射名 ~ "”的值应为“" ~
                    定义.值类型 ~ "”，却得到“" ~ 值类型 ~ "”。");
        }
        值.类型 = 映射名;
    }

    /// 在值进入类型判断前，把记录或映射字面量绑定到期望的类型。
    private void 准备值(ref 节点 值, string 目标)
    {
        if (是记录类型名(目标) && 值.类 == 节点类.表字面 &&
            (值.类型 == "记录" || 是记录签名(值.类型)))
            检查记录字面量(值, 目标);
        if (是映射类型名(目标) && 值.类 == 节点类.表字面 &&
            值.名 == 映射类型)
            检查映射字面(值, 目标);
    }

    private bool 已知类型(string 类型)
    {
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
        return 是类型名(类型) || 是记录类型名(类型) || 是映射类型名(类型);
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

    private void 检查块(ref 节点 n)
    {
        foreach (i; 0 .. n.子.length)
            检查语句(n.子[i]);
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

    void 访问记录定义(ref 节点 n)
    {
    }

    void 访问映射定义(ref 节点 n)
    {
    }

    void 访问表字面(ref 节点 n)
    {
        if (n.名 == 映射类型)
        {
            if (n.类型 != 映射类型)
            {
                推断结果 = n.类型;
                return;
            }
            if (n.子.length == 0)
            {
                类型错误(n, "映射字面量需要目标映射类型或至少一个键值对。");
                推断结果 = 任意类型;
                return;
            }
            string 键类型;
            string 值类型;
            for (size_t i = 0; i + 1 < n.子.length; i += 2)
            {
                auto 实际键 = 推断(n.子[i]);
                auto 实际值 = 推断(n.子[i + 1]);
                if (i == 0)
                {
                    键类型 = 实际键;
                    值类型 = 实际值;
                }
                else
                {
                    if (实际键 != 键类型)
                        类型错误(n.子[i], "映射字面量的键类型不一致。");
                    if (实际值 != 值类型)
                        类型错误(n.子[i + 1], "映射字面量的值类型不一致。");
                }
            }
            n.类型 = 映射签名(键类型, 值类型);
            推断结果 = n.类型;
            return;
        }
        if (n.类型 == "记录")
        {
            auto 签名 = appender!string;
            签名.put("记录{");
            bool[string] 已见;
            foreach (i; 0 .. n.子.length)
            {
                auto 字段 = n.名表[i];
                if (字段 in 已见)
                    类型错误(n, "记录字段“" ~ 字段 ~ "”重复定义。");
                已见[字段] = true;
                if (i)
                    签名.put(",");
                签名.put(字段);
                签名.put(":");
                签名.put(推断(n.子[i]));
            }
            签名.put("}");
            n.类型 = 签名.data;
            推断结果 = n.类型;
            return;
        }
        if (n.类型.length > 0)
        {
            推断结果 = n.类型;
            return;
        }
        string 元素类型;
        bool 一致 = true;
        foreach (i; 0 .. n.子.length)
        {
            auto 类型 = 推断(n.子[i]);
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
                if (n.子.length > 0)
                    推断(n.子[0]);
                return 文类型;
            case "数值":
                if (n.子.length > 0)
                    推断(n.子[0]);
                return 数类型;
            case "类型":
                if (n.子.length > 0)
                    推断(n.子[0]);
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
                    auto 元素 = 表元素类型(表);
                    if (元素.length > 0)
                        准备值(n.子[2], 元素);
                    auto 实际 = 推断(n.子[2]);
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
                auto 表 = 推断(n.子[0]);
                要求表(n.子[0], 表, "“追加”");
                string 实际;
                if (n.子.length > 1)
                {
                    auto 元素 = 表元素类型(表);
                    if (元素.length > 0)
                        准备值(n.子[1], 元素);
                    实际 = 推断(n.子[1]);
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
                    推断(n.子[0]);
                return 空类型;
            default:
                return 任意类型;
        }
    }

    private string 推断取字段(ref 节点 n)
    {
        if (n.子.length != 2)
        {
            类型错误(n, "“取字段”需要记录与字段名两个参数。");
            return 任意类型;
        }
        auto 记录 = 推断(n.子[0]);
        auto 字段 = 字段名字面(n.子[1], "取字段");
        if (字段.length == 0)
            return 任意类型;
        string 字段类型;
        int 位置;
        if (!取记录字段(记录, 字段, 字段类型, 位置, n.子[1]))
            return 任意类型;
        n.字段序号 = 位置 + 1;
        return 字段类型;
    }

    private string 推断置字段(ref 节点 n)
    {
        if (n.子.length != 3)
        {
            类型错误(n, "“置字段”需要记录、字段名与值三个参数。");
            return 空类型;
        }
        auto 记录 = 推断(n.子[0]);
        auto 字段 = 字段名字面(n.子[1], "置字段");
        if (字段.length == 0)
            return 空类型;
        string 字段类型;
        int 位置;
        if (!取记录字段(记录, 字段, 字段类型, 位置, n.子[1]))
            return 空类型;
        准备值(n.子[2], 字段类型);
        auto 实际 = 推断(n.子[2]);
        if (!可赋值值(字段类型, 实际))
            类型错误(n.子[2], "类型不匹配：记录“" ~ 记录 ~ "”的字段“" ~
                字段 ~ "”应为“" ~ 字段类型 ~ "”，却得到“" ~ 实际 ~ "”。");
        n.字段序号 = 位置 + 1;
        return 空类型;
    }

    private bool 取映射键值类型(string 映射类型, out string 键类型, out string 值类型,
        ref 节点 来源, string 调用)
    {
        键类型 = "";
        值类型 = "";
        if (映射类型 == 任意类型)
        {
            键类型 = 任意类型;
            值类型 = 任意类型;
            return true;
        }
        if (解析映射签名(映射类型, 键类型, 值类型))
            return true;
        映射定义 定义;
        if (!符号.取映射(映射类型, 定义))
        {
            类型错误(来源, "类型不匹配：“" ~ 调用 ~ "”需要映射，却得到“" ~ 映射类型 ~ "”。");
            return false;
        }
        键类型 = 定义.键类型;
        值类型 = 定义.值类型;
        return true;
    }

    private string 推断取映射(ref 节点 n)
    {
        if (n.子.length != 2)
        {
            类型错误(n, "“取映射”需要映射与键两个参数。");
            return 任意类型;
        }
        auto 映射 = 推断(n.子[0]);
        string 键类型;
        string 值类型;
        if (!取映射键值类型(映射, 键类型, 值类型, n.子[0], "取映射"))
            return 任意类型;
        准备值(n.子[1], 键类型);
        auto 实际 = 推断(n.子[1]);
        if (!可赋值值(键类型, 实际))
            类型错误(n.子[1], "类型不匹配：映射“" ~ 映射 ~ "”的键应为“" ~
                键类型 ~ "”，却得到“" ~ 实际 ~ "”。");
        return 值类型;
    }

    private string 推断置映射(ref 节点 n)
    {
        if (n.子.length != 3)
        {
            类型错误(n, "“置映射”需要映射、键与值三个参数。");
            return 空类型;
        }
        auto 映射 = 推断(n.子[0]);
        string 键类型;
        string 值类型;
        if (!取映射键值类型(映射, 键类型, 值类型, n.子[0], "置映射"))
            return 空类型;
        准备值(n.子[1], 键类型);
        auto 实际键 = 推断(n.子[1]);
        if (!可赋值值(键类型, 实际键))
            类型错误(n.子[1], "类型不匹配：映射“" ~ 映射 ~ "”的键应为“" ~
                键类型 ~ "”，却得到“" ~ 实际键 ~ "”。");
        准备值(n.子[2], 值类型);
        auto 实际值 = 推断(n.子[2]);
        if (!可赋值值(值类型, 实际值))
            类型错误(n.子[2], "类型不匹配：映射“" ~ 映射 ~ "”的值应为“" ~
                值类型 ~ "”，却得到“" ~ 实际值 ~ "”。");
        return 空类型;
    }

    private string 推断映射含键(ref 节点 n)
    {
        if (n.子.length != 2)
        {
            类型错误(n, "“映射含键”需要映射与键两个参数。");
            return 真伪类型;
        }
        auto 映射 = 推断(n.子[0]);
        string 键类型;
        string 值类型;
        if (!取映射键值类型(映射, 键类型, 值类型, n.子[0], "映射含键"))
            return 真伪类型;
        准备值(n.子[1], 键类型);
        auto 实际 = 推断(n.子[1]);
        if (!可赋值值(键类型, 实际))
            类型错误(n.子[1], "类型不匹配：映射“" ~ 映射 ~ "”的键应为“" ~
                键类型 ~ "”，却得到“" ~ 实际 ~ "”。");
        return 真伪类型;
    }

    private string 推断映射长度(ref 节点 n)
    {
        if (n.子.length != 1)
        {
            类型错误(n, "“映射长度”需要一个映射参数。");
            return 数类型;
        }
        auto 映射 = 推断(n.子[0]);
        string 键类型;
        string 值类型;
        取映射键值类型(映射, 键类型, 值类型, n.子[0], "映射长度");
        return 数类型;
    }

    private string 推断映射键值(ref 节点 n, bool 取键)
    {
        auto 调用 = 取键 ? "映射键" : "映射值";
        if (n.子.length != 1)
        {
            类型错误(n, "“" ~ 调用 ~ "”需要一个映射参数。");
            return 表类型;
        }
        auto 映射 = 推断(n.子[0]);
        string 键类型;
        string 值类型;
        if (!取映射键值类型(映射, 键类型, 值类型, n.子[0], 调用))
            return 表类型;
        return 带元素表类型(取键 ? 键类型 : 值类型);
    }

    /// 同时支持具名记录与字面量推断出的结构记录。
    private bool 取记录字段(string 记录, string 字段, out string 字段类型, out int 位置,
        ref 节点 来源)
    {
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
        if (可赋值(目标, 源))
            return true;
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

    private void 检查内置参数之一(ref 节点 n, int 序号, string 甲, string 乙)
    {
        if (序号 >= n.子.length)
            return;
        auto 实际 = 推断(n.子[序号]);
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
        auto 实际 = 推断(n.子[序号]);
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
            auto 实际 = 推断(n.子[i]);
            if (!可赋值值(参数类型[i], 实际))
                类型错误(n.子[i], "类型不匹配：" ~ 描述 ~ "的第 " ~ to!string(i + 1) ~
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
