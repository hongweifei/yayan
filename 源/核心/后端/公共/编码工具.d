module 后端.公共.编码工具;

/// 把数值向上对齐到指定对齐的倍数；对齐不大于一时原样返回。
ulong 对齐向上(ulong 值, ulong 对齐)
{
    if (对齐 <= 1)
        return 值;
    const 余数 = 值 % 对齐;
    return 余数 == 0 ? 值 : 值 + (对齐 - 余数);
}

/// 在字节数组指定偏移处写入一个小端六十四位整数。
/// 调用方保证偏移之后的八个字节均存在。
void 写小端64(ref ubyte[] 数据, ulong 偏移, ulong 值)
{
    foreach (序号; 0 .. 8)
        数据[cast(size_t)偏移 + 序号] = cast(ubyte)((值 >> (8 * 序号)) & 0xFF);
}
