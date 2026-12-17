module 测试.解析器.字节读取;

import std.format : format;

/// 带严格边界检查的小端与大端字节读取器。
class 字节读取器
{
    const(ubyte)[] 字节;
    string[] 问题;

    this(const(ubyte)[] 输入)
    {
        字节 = 输入;
    }

    bool 在范围内(ulong 偏移, ulong 长度) const
    {
        if (偏移 > cast(ulong)字节.length)
            return false;
        return 长度 <= cast(ulong)字节.length - 偏移;
    }

    bool 取切片(ulong 偏移, ulong 长度, string 字段, out const(ubyte)[] 切片)
    {
        切片 = null;
        if (!在范围内(偏移, 长度))
        {
            问题 ~= format("%s 越界：偏移 %s，长度 %s，文件大小 %s。",
                字段, 偏移, 长度, 字节.length);
            return false;
        }
        切片 = 字节[cast(size_t)偏移 .. cast(size_t)(偏移 + 长度)];
        return true;
    }

    bool 读u8(ulong 偏移, string 字段, out ubyte 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 1, 字段, 切片))
            return false;
        值 = 切片[0];
        return true;
    }

    bool 读u16(ulong 偏移, string 字段, out ushort 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 2, 字段, 切片))
            return false;
        值 = cast(ushort)(cast(ushort)切片[0] | (cast(ushort)切片[1] << 8));
        return true;
    }

    bool 读u32(ulong 偏移, string 字段, out uint 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 4, 字段, 切片))
            return false;
        值 = cast(uint)切片[0] |
            (cast(uint)切片[1] << 8) |
            (cast(uint)切片[2] << 16) |
            (cast(uint)切片[3] << 24);
        return true;
    }

    bool 读u64(ulong 偏移, string 字段, out ulong 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 8, 字段, 切片))
            return false;
        foreach (i; 0 .. 8)
            值 |= cast(ulong)切片[i] << (8 * i);
        return true;
    }

    bool 读大端u32(ulong 偏移, string 字段, out uint 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 4, 字段, 切片))
            return false;
        值 = (cast(uint)切片[0] << 24) |
            (cast(uint)切片[1] << 16) |
            (cast(uint)切片[2] << 8) |
            cast(uint)切片[3];
        return true;
    }

    bool 读大端u64(ulong 偏移, string 字段, out ulong 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 8, 字段, 切片))
            return false;
        foreach (i; 0 .. 8)
            值 |= cast(ulong)切片[i] << (8 * (7 - i));
        return true;
    }

    /// 读取固定长度的零填充名称字段。
    bool 读名称(ulong 偏移, size_t 长度, string 字段, out string 名称)
    {
        名称 = "";
        const(ubyte)[] 切片;
        if (!取切片(偏移, 长度, 字段, 切片))
            return false;
        size_t 有效 = 0;
        while (有效 < 切片.length && 切片[有效] != 0)
            有效++;
        名称 = cast(string)(切片[0 .. 有效].idup);
        return true;
    }

    /// 读取零结尾字符串；最大长度为零表示读到文件末尾。
    bool 读零结尾(ulong 偏移, ulong 最大长, string 字段, out string 文本)
    {
        文本 = "";
        if (偏移 > cast(ulong)字节.length)
        {
            问题 ~= format("%s 越界：偏移 %s，文件大小 %s。",
                字段, 偏移, 字节.length);
            return false;
        }
        ulong 可读 = cast(ulong)字节.length - 偏移;
        ulong 上限 = 最大长 == 0 || 最大长 > 可读 ? 可读 : 最大长;
        ulong 结束 = 0;
        while (结束 < 上限 && 字节[cast(size_t)(偏移 + 结束)] != 0)
            结束++;
        if (结束 >= 上限)
        {
            问题 ~= format("%s 未在边界内找到零结束字节：偏移 %s，最大长度 %s。",
                字段, 偏移, 上限);
            return false;
        }
        const(ubyte)[] 切片 = 字节[cast(size_t)偏移 .. cast(size_t)(偏移 + 结束)];
        文本 = cast(string)切片.idup;
        return true;
    }
}
