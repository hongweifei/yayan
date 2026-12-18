module 后端.格式.ELF实现.符号节;

import 后端.接口.映像材料;
import 后端.格式.公共.字节缓冲;
import 后端.格式.公共.符号表;

/// ELF .symtab/.strtab 构造结果与节头所需信息。
struct ELF符号数据
{
    ubyte[] 符号表;
    ubyte[] 字符串表;
    ulong 符号数;
    ulong 首非本地符号;
}

/// 构造 ELF64 .symtab 与 .strtab：空符号 + 材料函数符号，st_value 为最终虚拟地址，
/// 本地符号在前、入口等外部符号在后，sh_info 指向首个非本地符号。
ELF符号数据 生成ELF符号表(const ref 映像材料 材料, ulong 代码虚拟基址)
{
    auto 函数符号 = 构建函数符号(材料);
    字符串表 串表 = 字符串表.构造(true);
    字节缓冲 符号缓冲;
    符号缓冲.写零(24); // 空符号

    ulong 本地符号数 = 0;
    foreach (符号; 函数符号)
    {
        const ulong 名称偏移 = 串表.添加(符号.名称);
        const bool 是外部 = 符号.绑定 == 符号绑定.外部;
        if (!是外部)
            本地符号数++;
        符号缓冲.写u32(cast(uint)名称偏移);
        符号缓冲.写u8(cast(ubyte)(((是外部 ? 1 : 0) << 4) | 2)); // STB_* | STT_FUNC
        符号缓冲.写u8(0); // st_other
        符号缓冲.写u16(1); // .text 节索引
        符号缓冲.写u64(代码虚拟基址 + 符号.偏移);
        符号缓冲.写u64(0); // st_size
    }

    ELF符号数据 结果;
    结果.符号表 = 符号缓冲.数据;
    结果.字符串表 = 串表.数据;
    结果.符号数 = 1 + 函数符号.length;
    结果.首非本地符号 = 1 + 本地符号数;
    return 结果;
}
