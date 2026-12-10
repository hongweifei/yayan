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
/// “键”是包含模块命名空间的完整名称，“名”是定义处的短名。
struct 记录定义
{
    string 名;
    string 键;
    string 命名空间;
    string[] 字段名;
    string[] 字段类型;
    int 行;
    int 列;
    string 文件;
}

/// 一条映射类型定义。键类型与值类型决定映射元素。
/// “键”是包含模块命名空间的完整名称，“名”是定义处的短名。
struct 映射定义
{
    string 名;
    string 键;
    string 命名空间;
    string 键类型;
    string 值类型;
    int 行;
    int 列;
    string 文件;
}

/// 一条枚举类型定义。案例按定义顺序编号，序号从 1 开始。
/// “键”是包含模块命名空间的完整名称，“名”是定义处的短名。
struct 枚举定义
{
    string 名;
    string 键;
    string 命名空间;
    string[] 案例名;
    /// 每个案例的载荷字段名与字段类型，按案例顺序排列；没有载荷的案例为空数组。
    string[][] 案例字段名;
    string[][] 案例字段类型;
    int 行;
    int 列;
    string 文件;
}

/// 一条细化类型定义。基础类型给出取值范围，校验函数给出判定依据。
/// “编译时”为真表示校验在编译期求值，为假表示在运行时求值。
struct 细化定义
{
    string 名;
    string 键;
    string 命名空间;
    string 基础类型;
    string 校验函数名;
    string 校验函数键;
    bool 编译时;
    int 行;
    int 列;
    string 文件;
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
    /// 顶层预扫描先登记签名时为真；正式定义解析后清除。
    bool 预登记;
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
    private 映射定义[string] 映射表;
    private string[] 映射顺序;
    private 枚举定义[string] 枚举表;
    private string[] 枚举顺序;
    private 细化定义[string] 细化表;
    private string[] 细化顺序;

    /// 登记细化类型；完整键已存在时返回 false。
    bool 添加细化(细化定义 定义)
    {
        auto 键 = 定义.键.length > 0 ? 定义.键 : 定义.名;
        if (键 in 细化表)
            return false;
        定义.键 = 键;
        细化表[键] = 定义;
        细化顺序 ~= 键;
        return true;
    }

    /// 按登记顺序返回全部细化类型定义。
    细化定义[] 全部细化()
    {
        细化定义[] 结果;
        结果.reserve(细化顺序.length);
        foreach (键; 细化顺序)
            结果 ~= 细化表[键];
        return 结果;
    }

    /// 读取细化类型定义。名称按完整键匹配。
    bool 取细化(string 键, out 细化定义 定义)
    {
        if (键 in 细化表)
        {
            定义 = 细化表[键];
            return true;
        }
        return false;
    }

    /// 登记记录类型；完整键已存在时返回 false。
    bool 添加记录(记录定义 定义)
    {
        auto 键 = 定义.键.length > 0 ? 定义.键 : 定义.名;
        if (键 in 记录表)
            return false;
        定义.键 = 键;
        记录表[键] = 定义;
        记录顺序 ~= 键;
        return true;
    }

    /// 按登记顺序返回全部记录类型定义。
    记录定义[] 全部记录()
    {
        记录定义[] 结果;
        结果.reserve(记录顺序.length);
        foreach (键; 记录顺序)
            结果 ~= 记录表[键];
        return 结果;
    }

    /// 读取记录类型定义。名称按完整键匹配。
    bool 取记录(string 键, out 记录定义 定义)
    {
        if (键 in 记录表)
        {
            定义 = 记录表[键];
            return true;
        }
        return false;
    }

    /// 更新记录类型的字段类型；用于把模块内短名规范为完整键。
    void 设记录字段类型(string 键, int 序号, string 类型)
    {
        if (键 !in 记录表)
            return;
        auto 定义 = 记录表[键];
        if (序号 < 0 || 序号 >= 定义.字段类型.length)
            return;
        定义.字段类型[序号] = 类型;
        记录表[键] = 定义;
    }

    /// 登记映射类型；完整键已存在时返回 false。
    bool 添加映射(映射定义 定义)
    {
        auto 键 = 定义.键.length > 0 ? 定义.键 : 定义.名;
        if (键 in 映射表)
            return false;
        定义.键 = 键;
        映射表[键] = 定义;
        映射顺序 ~= 键;
        return true;
    }

    /// 按登记顺序返回全部映射类型定义。
    映射定义[] 全部映射()
    {
        映射定义[] 结果;
        结果.reserve(映射顺序.length);
        foreach (键; 映射顺序)
            结果 ~= 映射表[键];
        return 结果;
    }

    /// 读取映射类型定义。名称按完整键匹配。
    bool 取映射(string 键, out 映射定义 定义)
    {
        if (键 in 映射表)
        {
            定义 = 映射表[键];
            return true;
        }
        return false;
    }

    /// 更新映射类型的键类型与值类型；用于把模块内短名规范为完整键。
    void 设映射类型(string 键, string 键类型, string 值类型)
    {
        if (键 !in 映射表)
            return;
        auto 定义 = 映射表[键];
        定义.键类型 = 键类型;
        定义.值类型 = 值类型;
        映射表[键] = 定义;
    }

    /// 登记枚举类型；完整键已存在时返回 false。
    bool 添加枚举(枚举定义 定义)
    {
        auto 键 = 定义.键.length > 0 ? 定义.键 : 定义.名;
        if (键 in 枚举表)
            return false;
        定义.键 = 键;
        枚举表[键] = 定义;
        枚举顺序 ~= 键;
        return true;
    }

    /// 按登记顺序返回全部枚举类型定义。
    枚举定义[] 全部枚举()
    {
        枚举定义[] 结果;
        结果.reserve(枚举顺序.length);
        foreach (键; 枚举顺序)
            结果 ~= 枚举表[键];
        return 结果;
    }

    /// 读取枚举类型定义。名称按完整键匹配。
    bool 取枚举(string 键, out 枚举定义 定义)
    {
        if (键 in 枚举表)
        {
            定义 = 枚举表[键];
            return true;
        }
        return false;
    }

    /// 就地补上某个案例的载荷字段。
    void 设案例载荷(string 键, int 序号, string[] 字段名, string[] 字段类型)
    {
        if (键 !in 枚举表)
            return;
        auto 定义 = 枚举表[键];
        if (序号 < 1 || 序号 > 定义.案例名.length)
            return;
        if (定义.案例字段名.length < 定义.案例名.length)
        {
            foreach (c; 定义.案例名)
            {
                定义.案例字段名 ~= string[].init;
                定义.案例字段类型 ~= string[].init;
            }
        }
        定义.案例字段名[序号 - 1] = 字段名;
        定义.案例字段类型[序号 - 1] = 字段类型;
        枚举表[键] = 定义;
    }

    /// 案例在定义中的序号，从 1 开始；案例不存在时返回 0。
    int 案例序号(string 键, string 案例)
    {
        if (键 !in 枚举表)
            return 0;
        foreach (i, 名; 枚举表[键].案例名)
        {
            if (名 == 案例)
                return cast(int) i + 1;
        }
        return 0;
    }

    /// 读取某个案例的载荷字段。字段不存在时返回 false。
    bool 取案例字段(string 键, string 案例, string 字段, out string 类型, out int 序号)
    {
        类型 = "";
        序号 = -1;
        if (键 !in 枚举表)
            return false;
        auto 定义 = 枚举表[键];
        auto 案例位 = 案例序号(键, 案例);
        if (案例位 == 0 || 案例位 - 1 >= 定义.案例字段名.length)
            return false;
        foreach (i, 名; 定义.案例字段名[案例位 - 1])
        {
            if (名 == 字段)
            {
                序号 = cast(int) i;
                类型 = i < 定义.案例字段类型[案例位 - 1].length ?
                    定义.案例字段类型[案例位 - 1][i] : "";
                return true;
            }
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

    /// 预登记函数签名。同名键已存在时返回原编号。
    int 预登记函数(string 名, string 函数键, int 参数个数, int 行, int 列)
    {
        if (函数键 in 函数索引)
            return 函数索引[函数键];
        auto 编号 = 添加函数(名, 函数键, 参数个数, 行, 列);
        if (编号 > 0)
            全部[编号 - 1].预登记 = true;
        return 编号;
    }

    /// 判断编号对应的函数是否仍是预登记状态。
    bool 是预登记(int 编号)
    {
        return 编号 > 0 && 编号 <= 全部.length && 全部[编号 - 1].预登记;
    }

    /// 正式定义解析后确认签名，写入参数个数与位置。
    void 确认登记(int 编号, int 参数个数, int 行, int 列)
    {
        if (编号 <= 0 || 编号 > 全部.length)
            return;
        全部[编号 - 1].预登记 = false;
        全部[编号 - 1].参数个数 = 参数个数;
        全部[编号 - 1].行 = 行;
        全部[编号 - 1].列 = 列;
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
