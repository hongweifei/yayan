module 后端.C.字面量;

import std.array : appender;
import std.format : format;

/// 把数值写成 C 的双精度字面量。整数补上“.0”，保持双精度类型。
string 双精度字面量(double 值)
{
    long 整 = cast(long) 值;
    if (cast(double) 整 == 值 && 值 > -1e15 && 值 < 1e15)
        return format("%d.0", 整);
    return format("%.17g", 值);
}

/// 把 UTF-8 文本写成 C 字符串字面量，非可打印字节使用三位八进制转义。
string C字符串(string s)
{
    auto b = appender!string;
    b.put("\"");
    foreach (ubyte c; cast(const(ubyte)[]) s)
    {
        switch (c)
        {
            case '"': b.put("\\\""); break;
            case '\\': b.put("\\\\"); break;
            case '\n': b.put("\\n"); break;
            case '\r': b.put("\\r"); break;
            case '\t': b.put("\\t"); break;
            default:
                if (c >= 32 && c < 127)
                    b.put(cast(char) c);
                else
                    b.put(format("\\%03o", c));
        }
    }
    b.put("\"");
    return b.data;
}
