module 公共.诊断代码;

/// 诊断的严重级别。当前编译器只产生错误，警告与提示为后续工具保留。
enum 诊断严重性 : ubyte
{
    错误,
    警告,
    提示
}

/// JSON 与编辑器协议使用的稳定名称。
string 严重性名(诊断严重性 严重性)
{
    final switch (严重性)
    {
        case 诊断严重性.错误:
            return "error";
        case 诊断严重性.警告:
            return "warning";
        case 诊断严重性.提示:
            return "info";
    }
}
