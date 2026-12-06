module 基础.JSON;

import std.array : appender, Appender;
import std.format : format;

/// 向缓冲区写入带引号的 JSON 字符串字面量。
void 写JSON字符串(ref Appender!string 缓冲, string 文本)
{
    缓冲.put("\"");
    foreach (ubyte 字节; cast(const(ubyte)[]) 文本)
    {
        switch (字节)
        {
            case '"': 缓冲.put("\\\""); break;
            case '\\': 缓冲.put("\\\\"); break;
            case '\b': 缓冲.put("\\b"); break;
            case '\f': 缓冲.put("\\f"); break;
            case '\n': 缓冲.put("\\n"); break;
            case '\r': 缓冲.put("\\r"); break;
            case '\t': 缓冲.put("\\t"); break;
            default:
                if (字节 < 0x20)
                    缓冲.put(format("\\u%04x", 字节));
                else
                    缓冲.put(cast(char) 字节);
        }
    }
    缓冲.put("\"");
}

/// 返回带引号的 JSON 字符串字面量。
string JSON字符串(string 文本)
{
    auto 缓冲 = appender!string;
    写JSON字符串(缓冲, 文本);
    return 缓冲.data;
}
