module 前端.词法.词法单元;

/// 词法单位类别。
enum 词类
{
    标识,
    关键字,
    数,
    文,
    标点,
    结束
}

/// 词法单位。行、列与起始位置用于诊断。
struct 词
{
    词类 类;
    string 文;
    string 键;
    double 值;
    /// 整数常量的精确位模式。小数或超出六十四位的数值保持为假。
    ulong 整数值;
    bool 有整数值;
    int 行;
    int 列;
    size_t 起;
}
