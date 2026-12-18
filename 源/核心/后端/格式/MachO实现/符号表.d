module 后端.格式.MachO实现.符号表;

import 后端.接口.映像材料;
import 后端.格式.公共.字节缓冲;
import 后端.格式.公共.符号表;

/// Mach-O LC_SYMTAB 与 LC_DYSYMTAB 所需符号数据。
struct MachO符号数据
{
    ubyte[] 符号表;
    ubyte[] 字符串表;
    ulong 符号数;
    ulong 本地符号数;
    ulong 外部符号数;
}

/// 构造 nlist_64 符号表：含 __TEXT,__text 与 __DATA,__data 节区符号，
/// 随后是材料函数符号（N_SECT，值为相对装载基址的地址），本地在前、入口外部在后。
MachO符号数据 生成MachO符号表(const ref 映像材料 材料, ulong 文本偏移,
    ulong 数据文件偏移, bool 有导入)
{
    字符串表 串表 = 字符串表.构造(true);
    字节缓冲 符号缓冲;

    const uint 文本节序号 = 1;
    const uint 数据节序号 = cast(uint)((有导入 ? 2 : 1) + 1);

    // 节区符号。
    const ulong 文本节名称偏移 = 串表.添加("__text");
    写符号项(符号缓冲, 文本节名称偏移, 0x0E, cast(ubyte)文本节序号, 0, 文本偏移);
    const ulong 数据节名称偏移 = 串表.添加("__data");
    写符号项(符号缓冲, 数据节名称偏移, 0x0E, cast(ubyte)数据节序号, 0, 数据文件偏移);

    auto 函数符号 = 构建函数符号(材料);
    ulong 本地函数数 = 0;
    foreach (符号; 函数符号)
    {
        const bool 是外部 = 符号.绑定 == 符号绑定.外部;
        if (!是外部)
            本地函数数++;
        const ulong 名称偏移 = 串表.添加(符号.名称);
        const ubyte 类型 = cast(ubyte)(0x0E | (是外部 ? 0x01 : 0)); // N_SECT | N_EXT
        const ulong 相对地址 = 文本偏移 + 符号.偏移;
        写符号项(符号缓冲, 名称偏移, 类型, cast(ubyte)文本节序号, 0, 相对地址);
    }

    MachO符号数据 结果;
    结果.符号表 = 符号缓冲.数据;
    结果.字符串表 = 串表.数据;
    结果.符号数 = 2 + 函数符号.length;
    结果.本地符号数 = 2 + 本地函数数;
    结果.外部符号数 = 函数符号.length - 本地函数数;
    return 结果;
}

private void 写符号项(ref 字节缓冲 缓冲, ulong 名称偏移, ubyte 类型, ubyte 节序号,
    ushort 描述, ulong 值)
{
    缓冲.写u32(cast(uint)名称偏移);
    缓冲.写u8(类型);
    缓冲.写u8(节序号);
    缓冲.写u16(描述);
    缓冲.写u64(值);
}
