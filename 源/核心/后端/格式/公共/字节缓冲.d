module 后端.格式.公共.字节缓冲;

/// 小端字节缓冲区。所有格式头与普通字段均为小端；签名结构使用显式大端写入函数。
struct 字节缓冲
{
    ubyte[] 数据;

    void 追加(const(ubyte)[] 片段)
    {
        数据 ~= 片段;
    }

    void 写u8(ubyte 值)
    {
        数据 ~= 值;
    }

    void 写u16(ushort 值)
    {
        数据 ~= cast(ubyte)(值 & 0xFF);
        数据 ~= cast(ubyte)((值 >> 8) & 0xFF);
    }

    void 写u32(uint 值)
    {
        数据 ~= cast(ubyte)(值 & 0xFF);
        数据 ~= cast(ubyte)((值 >> 8) & 0xFF);
        数据 ~= cast(ubyte)((值 >> 16) & 0xFF);
        数据 ~= cast(ubyte)((值 >> 24) & 0xFF);
    }

    void 写u64(ulong 值)
    {
        foreach (i; 0 .. 8)
            数据 ~= cast(ubyte)((值 >> (8 * i)) & 0xFF);
    }

    void 写u32大端(uint 值)
    {
        foreach (i; 0 .. 4)
            数据 ~= cast(ubyte)((值 >> (8 * (3 - i))) & 0xFF);
    }

    void 写u64大端(ulong 值)
    {
        foreach (i; 0 .. 8)
            数据 ~= cast(ubyte)((值 >> (8 * (7 - i))) & 0xFF);
    }

    void 写零(ulong 个数)
    {
        if (个数 > cast(ulong)size_t.max)
            throw new Exception("字节缓冲：零填充长度过大。");
        const 旧长 = 数据.length;
        const 新长 = 旧长 + cast(size_t)个数;
        if (新长 < 旧长)
            throw new Exception("字节缓冲：长度溢出。");
        数据.length = 新长;
        数据[旧长 .. 新长] = 0;
    }

    void 补零到(ulong 目标长度)
    {
        if (目标长度 < 数据.length)
            throw new Exception("字节缓冲：目标长度小于当前长度。");
        if (目标长度 > 数据.length)
            写零(目标长度 - 数据.length);
    }

    void 对齐到(ulong 对齐, ubyte 填充 = 0)
    {
        const 目标 = 对齐向上(数据.length, 对齐);
        if (目标 == 数据.length)
            return;
        if (填充 == 0)
        {
            补零到(目标);
            return;
        }
        while (数据.length < 目标)
            数据 ~= 填充;
    }
}

/// 把 值 向上对齐到 对齐 的倍数；对齐 <= 1 时原样返回。
ulong 对齐向上(ulong 值, ulong 对齐)
{
    if (对齐 <= 1)
        return 值;
    const 余数 = 值 % 对齐;
    if (余数 == 0)
        return 值;
    return 值 + (对齐 - 余数);
}

void 检查范围(const(ubyte)[] 字节, ulong 偏移, ulong 长度, string 上下文)
{
    if (偏移 > cast(ulong)字节.length ||
        长度 > cast(ulong)字节.length - 偏移)
        throw new Exception(上下文 ~ "：偏移越界。");
}

void 写u8到(ref ubyte[] 字节, ulong 偏移, ubyte 值, string 上下文)
{
    检查范围(字节, 偏移, 1, 上下文);
    字节[cast(size_t)偏移] = 值;
}

void 写u16到(ref ubyte[] 字节, ulong 偏移, ushort 值, string 上下文)
{
    检查范围(字节, 偏移, 2, 上下文);
    const 起点 = cast(size_t)偏移;
    字节[起点] = cast(ubyte)(值 & 0xFF);
    字节[起点 + 1] = cast(ubyte)((值 >> 8) & 0xFF);
}

void 写u32到(ref ubyte[] 字节, ulong 偏移, uint 值, string 上下文)
{
    检查范围(字节, 偏移, 4, 上下文);
    foreach (i; 0 .. 4)
        字节[cast(size_t)偏移 + i] = cast(ubyte)((值 >> (8 * i)) & 0xFF);
}

void 写u64到(ref ubyte[] 字节, ulong 偏移, ulong 值, string 上下文)
{
    检查范围(字节, 偏移, 8, 上下文);
    foreach (i; 0 .. 8)
        字节[cast(size_t)偏移 + i] = cast(ubyte)((值 >> (8 * i)) & 0xFF);
}

uint 取u32(const(ubyte)[] 字节, ulong 偏移, string 上下文)
{
    检查范围(字节, 偏移, 4, 上下文);
    uint 值;
    foreach (i; 0 .. 4)
        值 |= cast(uint)字节[cast(size_t)偏移 + i] << (8 * i);
    return 值;
}
