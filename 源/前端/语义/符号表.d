module 前端.语义.符号表;

import std.conv : to;

/// 符号的种类。变量、参数与循环变量共享同一套词法作用域规则，
/// 函数符号保存参数类型、返回类型和完整函数键。
enum 符号种类 : ubyte
{
    全局变量,
    局部变量,
    参数,
    循环变量,
    函数
}

/// 一条记录类型定义。字段顺序决定记录值的存储顺序。
struct 记录定义
{
    string 名;
    string[] 字段名;
    string[] 字段类型;
    int 行;
    int 列;
}

/// 一个已声明的名称。语法树只保存编号，类型状态统一保存在符号表。
struct 符号
{
    string 名;
    string 类型;
    符号种类 种类;
    int 行;
    int 列;
    string 函数键;
    int 参数个数;
    string[] 参数类型;
    string 返回类型;
    /// 表变量由字面量推断出元素类型时为真；显式标注为假。
    bool 推断;
}

/// 一次编译共享的符号表。变量符号允许在不同作用域重名，函数键必须唯一。
class 符号表
{
    private 符号[] 全部;
    private int[string] 函数索引;
    private 记录定义[string] 记录表;
    private string[] 记录顺序;

    /// 登记记录类型；名称已存在时返回 false。
    bool 添加记录(记录定义 定义)
    {
        if (定义.名 in 记录表)
            return false;
        记录表[定义.名] = 定义;
        记录顺序 ~= 定义.名;
        return true;
    }

    /// 按登记顺序返回全部记录类型定义。
    记录定义[] 全部记录()
    {
        记录定义[] 结果;
        结果.reserve(记录顺序.length);
        foreach (名; 记录顺序)
            结果 ~= 记录表[名];
        return 结果;
    }

    /// 读取记录类型定义。
    bool 取记录(string 名, out 记录定义 定义)
    {
        if (名 in 记录表)
        {
            定义 = 记录表[名];
            return true;
        }
        return false;
    }

    int 添加变量(string 名, string 类型, 符号种类 种类, int 行, int 列)
    {
        符号 项;
        项.名 = 名;
        项.类型 = 类型;
        项.种类 = 种类;
        项.行 = 行;
        项.列 = 列;
        全部 ~= 项;
        return cast(int)全部.length;
    }

    int 添加函数(string 名, string 函数键, int 参数个数, int 行, int 列)
    {
        if (函数键 in 函数索引)
            return 0;
        符号 项;
        项.名 = 名;
        项.种类 = 符号种类.函数;
        项.行 = 行;
        项.列 = 列;
        项.函数键 = 函数键;
        项.参数个数 = 参数个数;
        全部 ~= 项;
        auto 编号 = cast(int)全部.length;
        函数索引[函数键] = 编号;
        return 编号;
    }

    int 函数(string 函数键)
    {
        if (函数键 in 函数索引)
            return 函数索引[函数键];
        return 0;
    }

    ref 符号 取(int 编号)
    {
        if (编号 <= 0 || 编号 > 全部.length)
            throw new Exception("内部错误：符号编号“" ~ 编号.to!string ~ "”不存在。");
        return 全部[编号 - 1];
    }

    void 设类型(int 编号, string 类型)
    {
        if (编号 > 0 && 编号 <= 全部.length)
            全部[编号 - 1].类型 = 类型;
    }
}
