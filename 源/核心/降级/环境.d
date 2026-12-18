module 降级.环境;

import 语言.语法树;
import std.string : strip, indexOf;
import 语言.类型;
import 后端.中间表示.基础;
import 后端.中间表示.指令;
import 后端.中间表示.模块;
import std.algorithm.searching : startsWith, endsWith;
import std.conv : to;
import 降级.标量 : 常量值;
import 降级.运行库契约 : 是运行库命名空间;

/// 降级模式配置。默认用于用户值程序；整模块原始模式用于运行库与平台适配模块。
struct 降级配置
{
    函数模式 默认模式 = 函数模式.值;
    /// 命名空间等于或前缀匹配这些模块的函数按原始函数降级。
    string[] 原始模块前缀;
    /// 显式指定原始模式的函数键，优先级高于值函数键。
    string[] 原始函数键;
    /// 显式指定值模式的函数键，优先级高于模块前缀。
    string[] 值函数键;
    bool 生成入口 = true;
    /// 发布构建可关闭“断言”内置函数：参数仍求值，但不调用运行库断言原语。
    bool 禁用断言 = false;
}

/// 函数键所属的命名空间：取最后一个间隔号之前的部分，根模块为空。
string 键命名空间(string 函数键)
{
    foreach_reverse (i, 字符; 函数键)
    {
        if (字符 == '·')
            return 函数键[0 .. i];
    }
    return "";
}

private bool 是命名空间前缀(string 命名空间, string 前缀)
{
    if (前缀.length == 0 || 命名空间.length < 前缀.length)
        return false;
    if (命名空间[0 .. 前缀.length] != 前缀)
        return false;
    return 命名空间.length == 前缀.length || 命名空间[前缀.length] == '·';
}

函数模式 解析函数模式(const ref 降级配置 配置, string 函数键, string 命名空间)
{
    foreach (键; 配置.原始函数键)
    {
        if (键 == 函数键)
            return 函数模式.原始;
    }
    foreach (键; 配置.值函数键)
    {
        if (键 == 函数键)
            return 函数模式.值;
    }
    auto 实际命名空间 = 命名空间.length > 0 ? 命名空间 : 键命名空间(函数键);
    foreach (前缀; 配置.原始模块前缀)
    {
        if (是命名空间前缀(实际命名空间, 前缀))
            return 函数模式.原始;
    }
    return 配置.默认模式;
}

struct 函数签名信息
{
    string 函数键;
    string 显示名;
    string 命名空间;
    函数模式 模式;
    bool 外部;
    string 外部符号;
    string[] 参数类型;
    string 返回类型;
    bool 可失败;
    bool 禁止尾调用;
}

/// 一次降级共享的模块构建状态。函数签名来自前端节点与外部声明，不重新做名称解析。
class 降级环境
{
    中间模块 模块;
    降级配置 配置;
    函数签名信息[string] 函数签名表;
    int[int] 全局符号索引;
    int[string] 全局名称索引;
    /// 常量声明节点、已求值结果与按符号登记的运行时常量全局索引。
    const(节点)*[int] 常量节点表;
    const(节点)*[string] 常量名称表;
    常量值[int] 常量缓存;
    bool[int] 常量求值中;
    int[int] 常量全局索引;
    /// 记录类型的字段布局：类型键到按声明顺序排列的字段名与字段类型。
    string[][string] 记录字段名表;
    string[][string] 记录字段类型表;

    void 登记记录布局(string 类型键, const(string)[] 字段名, const(string)[] 字段类型)
    {
        if (类型键.length == 0)
            return;
        记录字段名表[类型键] = 字段名.dup;
        记录字段类型表[类型键] = 字段类型.dup;
    }

    /// 按记录类型与字段名查字段序号（从 1 开始）与字段类型；查不到返回 false。
    bool 查字段布局(string 记录类型, string 字段名, out string 字段类型, out int 字段序号)
    {
        字段类型 = "";
        字段序号 = 0;
        记录类型 = 规范类型名(记录类型);
        auto 位置 = 记录类型 in 记录字段名表;
        if (位置 is null)
        {
            if (记录类型 == 错误类型)
            {
                记录字段名表[错误类型] = ["代码", "说明"];
                记录字段类型表[错误类型] = [文本类型, 文本类型];
                位置 = 错误类型 in 记录字段名表;
            }
            else if (记录类型.startsWith("记录{") && 记录类型.endsWith("}"))
            {
                // 结构记录签名的字段布局不进入符号表，按“字段:类型”逐项解析。
                string[] 名;
                string[] 型;
                auto 内容 = 记录类型["记录{".length .. $ - 1];
                size_t 起;
                int 层;
                foreach (i, c; 内容)
                {
                    if (c == '{') ++层;
                    else if (c == '}') --层;
                    else if (c == ',' && 层 == 0)
                    {
                        添加记录字段(内容[起 .. i], 名, 型);
                        起 = i + 1;
                    }
                }
                if (起 < 内容.length)
                    添加记录字段(内容[起 .. $], 名, 型);
                登记记录布局(记录类型, 名, 型);
                位置 = 记录类型 in 记录字段名表;
            }
        }
        if (位置 is null)
            return false;
        foreach (i, 名; *位置)
        {
            if (名 == 字段名)
            {
                字段序号 = cast(int) i + 1;
                auto 类型表 = 记录类型 in 记录字段类型表;
                if (类型表 !is null && i < (*类型表).length)
                    字段类型 = (*类型表)[i];
                return true;
            }
        }
        return false;
    }

    private static void 添加记录字段(string 项, ref string[] 名, ref string[] 型)
    {
        项 = 项.strip();
        auto 位置 = 项.indexOf(":");
        if (位置 < 0)
        {
            名 ~= 项;
            型 ~= 任意类型;
            return;
        }
        名 ~= 项[0 .. 位置];
        型 ~= 项[位置 + 1 .. $];
    }

    uint 登记文本(string 内容)
    {
        return 添加文本常量(模块, 内容);
    }

    int 查找全局(int 符号, string 名称)
    {
        if (符号 > 0)
        {
            auto 位置 = 符号 in 全局符号索引;
            if (位置 !is null)
                return *位置;
        }
        if (名称.length > 0)
        {
            auto 位置 = 名称 in 全局名称索引;
            if (位置 !is null)
                return *位置;
        }
        return -1;
    }

    bool 登记常量节点(ref const 节点 节点值)
    {
        auto 键 = 节点值.完整键.length > 0 ? 节点值.完整键 : 节点值.名;
        if (节点值.符号 > 0)
            常量节点表[节点值.符号] = &节点值;
        if (键.length > 0)
            常量名称表[键] = &节点值;
        if (节点值.名.length > 0 && !(节点值.名 in 常量名称表))
            常量名称表[节点值.名] = &节点值;
        return 节点值.符号 > 0;
    }

    const(节点)* 查常量节点(int 符号, string 完整键, string 名称)
    {
        if (符号 > 0)
        {
            auto 位置 = 符号 in 常量节点表;
            if (位置 !is null)
                return *位置;
        }
        if (完整键.length > 0)
        {
            auto 位置 = 完整键 in 常量名称表;
            if (位置 !is null)
                return *位置;
        }
        if (名称.length > 0)
        {
            auto 位置 = 名称 in 常量名称表;
            if (位置 !is null)
                return *位置;
        }
        return null;
    }

    bool 取常量缓存(int 符号, out 常量值 值)
    {
        if (符号 > 0)
        {
            auto 位置 = 符号 in 常量缓存;
            if (位置 !is null)
            {
                值 = *位置;
                return true;
            }
        }
        return false;
    }

    void 设常量缓存(int 符号, const ref 常量值 值)
    {
        if (符号 > 0)
            常量缓存[符号] = 值;
    }

    bool 常量是运行时全局(int 符号, string 完整键, string 名称)
    {
        if (符号 > 0 && 符号 in 常量全局索引)
            return true;
        return false;
    }

    int 查运行时常量全局(int 符号)
    {
        if (符号 > 0)
        {
            auto 位置 = 符号 in 常量全局索引;
            if (位置 !is null)
                return *位置;
        }
        return -1;
    }
}

/// 单个函数的指令与槽位构建器。槽位编号在本函数内统一增加，不区分寄存器。
class 函数构建器
{
    降级环境 环境;
    中间函数 函数;
    uint 下一个标号;
    int 当前行;
    int 当前列;
    string 当前文件;
    /// 当前语句起始位置；所有 IR 指令的源位置统一继承此粒度。
    int 语句行;
    int 语句列;
    string 语句文件;
    private int[int] 符号槽位;
    private uint[string] 名称槽位;

    this(降级环境 环境, string 函数键, string 显示名, string 命名空间,
        函数模式 模式, int 行, int 列, string 文件)
    {
        this.环境 = 环境;
        this.函数.函数键 = 函数键;
        this.函数.显示名 = 显示名;
        this.函数.命名空间 = 命名空间;
        this.函数.模式 = 模式;
        this.函数.诊断插桩 = !是运行库命名空间(函数键);
        this.函数.行 = 行;
        this.函数.列 = 列;
        this.函数.文件 = 文件;
        this.当前行 = 行;
        this.当前列 = 列;
        this.当前文件 = 文件;
        this.语句行 = 行;
        this.语句列 = 列;
        this.语句文件 = 文件;
    }

    uint 分配字槽位(string 名称, string 类型 = "", bool 是参数 = false,
        bool 是返回 = false)
    {
        槽位信息 信息;
        信息.编号 = cast(uint) 函数.槽位表.length;
        信息.类别 = 槽位类别.字;
        信息.名称 = 名称;
        信息.类型 = 类型;
        信息.是参数 = 是参数;
        信息.是返回 = 是返回;
        函数.槽位表 ~= 信息;
        return 信息.编号;
    }

    uint 分配值槽位(string 名称, string 类型 = "", bool 是参数 = false,
        bool 是返回 = false)
    {
        槽位信息 信息;
        信息.编号 = cast(uint) 函数.槽位表.length;
        信息.类别 = 槽位类别.值;
        信息.名称 = 名称;
        信息.类型 = 类型;
        信息.是参数 = 是参数;
        信息.是返回 = 是返回;
        函数.槽位表 ~= 信息;
        return 信息.编号;
    }

    void 绑定符号(int 符号, string 名称, uint 槽位)
    {
        if (符号 > 0)
            符号槽位[符号] = 槽位;
        if (名称.length > 0)
            名称槽位[名称] = 槽位;
    }

    bool 查找槽位(int 符号, string 名称, out uint 槽位)
    {
        if (符号 > 0)
        {
            auto 位置 = 符号 in 符号槽位;
            if (位置 !is null)
            {
                槽位 = *位置;
                return true;
            }
        }
        if (名称.length > 0)
        {
            auto 位置 = 名称 in 名称槽位;
            if (位置 !is null)
            {
                槽位 = *位置;
                return true;
            }
        }
        return false;
    }

    void 绑定位置(const ref 节点 节点值)
    {
        if (节点值.行 > 0)
        {
            当前行 = 节点值.行;
            当前列 = 节点值.列;
        }
        if (节点值.文件.length > 0)
            当前文件 = 节点值.文件;
    }

    /// 标记一条语句的开始，后续表达式求值生成的指令都继承该语句起点。
    void 开始语句(const ref 节点 语句)
    {
        if (语句.行 > 0)
        {
            语句行 = 语句.行;
            语句列 = 语句.列;
            if (语句.文件.length > 0)
                语句文件 = 语句.文件;
        }
    }

    /// 把语句位置重置为函数定义或入口默认位置。
    void 重置语句位置(int 行, int 列, string 文件)
    {
        if (行 > 0)
        {
            语句行 = 行;
            语句列 = 列;
        }
        if (文件.length > 0)
            语句文件 = 文件;
    }

    void 发出(指令 指令值)
    {
        if (指令值.文件.length == 0)
        {
            指令值.行 = 语句行;
            指令值.列 = 语句列;
            指令值.文件 = 语句文件;
        }
        函数.指令表 ~= 指令值;
    }

    uint 新标号()
    {
        return 下一个标号++;
    }

    uint 槽地址槽(uint 槽位, string 名称 = "地址")
    {
        auto 结果 = 分配字槽位(名称, 地址类型);
        发出(指令.取槽地址(结果, 槽位));
        return 结果;
    }

    uint 全局地址槽(uint 全局索引, string 名称 = "全局地址")
    {
        auto 结果 = 分配字槽位(名称, 地址类型);
        发出(指令.取全局地址(结果, 全局索引));
        return 结果;
    }

    uint 文本地址槽(string 内容, string 名称 = "文本地址")
    {
        auto 索引 = 环境.登记文本(内容);
        auto 结果 = 分配字槽位(名称, 地址类型);
        发出(指令.取文本对象(结果, 索引));
        return 结果;
    }

    uint 立即字槽(ulong 值, string 名称 = "立即数")
    {
        auto 结果 = 分配字槽位(名称, 长整数类型);
        发出(指令.立即数(结果, 值));
        return 结果;
    }

    uint 调用原语字(string 函数键, 槽位号[] 参数, string 名称 = "原语结果")
    {
        auto 结果 = 分配字槽位(名称);
        发出(指令.调用原始(结果, 函数键, 参数));
        return 结果;
    }

    void 调用原语(string 函数键, 槽位号[] 参数)
    {
        发出(指令.调用原始(无槽位, 函数键, 参数));
    }

    void 登记函数()
    {
        环境.模块.函数表 ~= 函数;
    }
}

/// 循环降级使用的跳出与继续目标标号。
struct 循环目标
{
    标号号 跳出标号;
    标号号 继续标号;
    /// 跳出或继续时需要保留的外层清理块数量；内层块清理在跳转前执行。
    size_t 清理深度;
}
