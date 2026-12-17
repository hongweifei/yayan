module 后端.格式.MachO实现.绑定流;

import 后端.接口.映像材料;
import 后端.格式.公共.字节缓冲;

private void 写ULEB(ref 字节缓冲 缓冲, ulong 值)
{
    do
    {
        ubyte 字节 = cast(ubyte)(值 & 0x7F);
        值 >>= 7;
        if (值 != 0)
            字节 |= 0x80;
        缓冲.写u8(字节);
    }
    while (值 != 0);
}

/// 生成 LC_DYLD_INFO_ONLY 非惰性绑定流：按导入顺序将符号绑定到 __DATA 的 GOT 槽。
ubyte[] 生成绑定流(const ref 映像材料 材料, const(size_t)[] 导入库序号, ulong 槽偏移)
{
    字节缓冲 绑定;
    foreach (i, 导入; 材料.导入表)
    {
        const size_t 序号 = 导入库序号[i];
        if (序号 <= 15)
            绑定.写u8(cast(ubyte)(0x10 | 序号));
        else
        {
            绑定.写u8(0x30); // SET_DYLIB_ORDINAL_ULEB
            写ULEB(绑定, 序号);
        }
        绑定.写u8(0x40); // SET_SYMBOL_TRAILING_FLAGS_IMM
        foreach (字符; 导入.名称)
            绑定.写u8(cast(ubyte)字符);
        绑定.写u8(0);
        绑定.写u8(0x51); // SET_TYPE_IMM | BIND_TYPE_POINTER
        绑定.写u8(0x72); // SET_SEGMENT_AND_OFFSET_ULEB，段索引 2 为 __DATA
        写ULEB(绑定, 槽偏移 + cast(ulong)i * 8);
        绑定.写u8(0x90); // DO_BIND
    }
    if (材料.导入表.length > 0)
        绑定.写u8(0x00); // DONE
    return 绑定.数据;
}
