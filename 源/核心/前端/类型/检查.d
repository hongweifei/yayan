module 前端.类型.检查;

// 检查器规则以 mixin 模板实例化到本类中，模板使用的通用符号在入口模块统一可见。
import std.array : appender;
import std.conv : to;
import std.format : format;
import std.math : floor, isFinite;
import std.string : indexOf, startsWith, endsWith;

import 公共.诊断 : 诊断错误, 编译错误, 抛错;

import 前端.编译状态 : 编译上下文;
import 语言.语法树;
import 语言.节点访问者 : 节点访问者, 接受;
import 前端.语义.符号表 : 符号表, 记录定义, 映射定义, 枚举定义, 细化定义;
import 语言.内置 : 是内置常量, 查找简单内置, 简单内置;
import 语言.类型;

import 前端.类型.检查器.语句 : 语句检查;
import 前端.类型.检查器.表达式 : 表达式检查;
import 前端.类型.检查器.准备 : 准备检查;
import 前端.类型.检查器.容器 : 容器检查;
import 前端.类型.细化求值 : 细化求值器, 细化求值异常;
import 前端.类型.检查器.类型规则 : 类型规则检查;
import 前端.类型.检查器.调用 : 调用检查;
import 前端.类型.检查器.字段与映射 : 字段与映射检查;

/// 对带有类型标注的程序做渐进静态检查。名称与作用域由语法分析登记，
/// 本检查器只读取符号编号并填写推断出的类型。
class 类型检查器 : 节点访问者
{
    private 符号表 符号;
    private 编译上下文 上下文;
    private string[] 当前返回类型;
    private string 推断结果;

    this(符号表 符号, 编译上下文 上下文 = null)
    {
        this.符号 = 符号;
        this.上下文 = 上下文;
    }

    private void 记录错误(编译错误 e)
    {
        if (上下文 is null)
            throw e;
        上下文.诊断 ~= e;
    }

    /// 独立子表达式出错时返回任意类型，让同一语句中的其他子表达式继续检查。
    private string 尝试推断(ref 节点 n)
    {
        try
            return 推断(n);
        catch (编译错误 e)
        {
            记录错误(e);
            return 任意类型;
        }
    }

    void 检查(ref 节点 程序)
    {
        try
            收集函数签名(程序);
        catch (编译错误 e)
            记录错误(e);

        foreach (定义; 符号.全部记录())
        {
            try
                检查记录定义(定义);
            catch (编译错误 e)
                记录错误(e);
        }
        foreach (定义; 符号.全部映射())
        {
            try
                检查映射定义(定义);
            catch (编译错误 e)
                记录错误(e);
        }
        foreach (定义; 符号.全部枚举())
        {
            try
                检查枚举定义(定义);
            catch (编译错误 e)
                记录错误(e);
        }

        // 函数体可以读取全局变量的类型，因此先检查函数。
        foreach (ref n; 程序.子)
        {
            if (n.类 != 节点类.函数定义)
                continue;
            try
                检查函数(n);
            catch (编译错误 e)
                记录错误(e);
        }

        // 全局声明与顶层语句在函数返回类型确定之后检查。
        foreach (n; 程序.子)
        {
            if (n.类 != 节点类.声明)
                continue;
            try
                检查声明(n);
            catch (编译错误 e)
                记录错误(e);
        }
        foreach (n; 程序.子)
        {
            if (n.类 == 节点类.函数定义 || n.类 == 节点类.声明 ||
                n.类 == 节点类.记录定义 || n.类 == 节点类.映射定义 ||
                n.类 == 节点类.枚举定义)
                continue;
            try
                检查语句(n);
            catch (编译错误 e)
                记录错误(e);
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
                try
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
                catch (编译错误 e)
                {
                    记录错误(e);
                    参数类型 ~= 任意类型;
                }
            }
            auto 编号 = n.符号;
            if (编号 > 0)
            {
                符号.取(编号).参数类型 = 参数类型;
                符号.取(编号).返回类型 = 任意类型;
                if (n.外部)
                {
                    foreach (i, 类型; 参数类型)
                    {
                        if (!是外部标量类型(类型))
                            类型错误(n, "外部函数“" ~ n.名 ~ "”的参数“" ~
                                n.名表[i] ~ "”不是标量类型“" ~ 类型 ~ "”。");
                    }
                    if (!是外部标量类型(n.类型) && n.类型 != 空类型)
                        类型错误(n, "外部函数“" ~ n.名 ~ "”的返回类型“" ~
                            n.类型 ~ "”不是标量类型。");
                    符号.取(编号).返回类型 = n.类型.length > 0 ? n.类型 : 空类型;
                }
            }
        }
    }

    private void 检查函数(ref 节点 n)
    {
        if (n.外部)
            return;
        auto 旧返回 = 当前返回类型;
        当前返回类型 = [];
        检查块(n.子[0]);
        auto 返回 = 汇总返回类型();
        n.类型 = 返回;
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

    private void 检查块(ref 节点 n)
    {
        foreach (i; 0 .. n.子.length)
        {
            try
                检查语句(n.子[i]);
            catch (编译错误 e)
                记录错误(e);
        }
    }

    private string 推断(ref 节点 n)
    {
        推断结果 = "";
        接受(n, this);
        return 推断结果;
    }

    private void 类型错误(ref 节点 n, string 消息)
    {
        抛错(n.行, n.列, 消息, "Y3001", n.文件);
    }

    // 规则模块只补充方法，入口类保留构造、遍历顺序与共享状态。
    mixin 语句检查!();
    mixin 表达式检查!();
    mixin 准备检查!();
    mixin 容器检查!();
    mixin 类型规则检查!();
    mixin 调用检查!();
    mixin 字段与映射检查!();
}

/// 对完整语法树执行渐进类型检查。提供上下文时，可恢复的错误会写入上下文。
void 检查类型(ref 节点 程序, 符号表 符号, 编译上下文 上下文 = null)
{
    auto 检查器 = new 类型检查器(符号, 上下文);
    检查器.检查(程序);
}
