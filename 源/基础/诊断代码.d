module 基础.诊断代码;

import std.algorithm.searching : canFind;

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

/// 未显式指定代码时，按消息内容归入稳定的诊断类别。
/// 显式的词法、语法和类型错误在抛出点传入更精确的代码。
string 默认诊断代码(string 说明)
{
    if (说明.canFind("内部错误"))
        return "Y0001";
    if (说明.canFind("类型") || 说明.canFind("参数应为"))
        return "Y3001";
    if (说明.canFind("项目") || 说明.canFind("清单") ||
        说明.canFind("模块") || 说明.canFind("依赖"))
        return "Y4001";
    if (说明.canFind("文件") || 说明.canFind("目录") ||
        说明.canFind("路径") || 说明.canFind("读取") || 说明.canFind("写入"))
        return "Y5001";
    return "Y2001";
}
