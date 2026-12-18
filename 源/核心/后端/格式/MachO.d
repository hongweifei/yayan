module 后端.格式.MachO;

import 公共.目标模型 : 架构类型, 格式类型;
import 后端.接口.映像材料;
import 后端.格式.公共.字节缓冲;
import 后端.格式.公共.数据区;
import 后端.格式.公共.修正;
import 后端.格式.MachO实现.代码签名 : 签名总长度, 生成签名;
import 后端.格式.MachO实现.绑定流 : 生成绑定流;
import 后端.格式.MachO实现.符号表 : MachO符号数据, 生成MachO符号表;

/// 写出 Mach-O 64 可执行文件。
///
/// 四段结构：__PAGEZERO、__TEXT（含 __text，导入时含 __stubs）、
/// __DATA（含 __data，导入时含 __got）、__LINKEDIT（绑定流与 ARM64 代码签名）。
/// 导入使用 LC_DYLD_INFO_ONLY 非惰性绑定流写入 __got；ARM64 额外生成
/// 大端 SuperBlob + CodeDirectory（SHA-256 页哈希）。
ubyte[] 写出MachO(ref const 映像材料 材料)
{
    if (材料.格式 != 格式类型.MachO64)
        throw new Exception("Mach-O 写出器：映像材料格式不是 Mach-O 64。");
    if (材料.入口偏移 >= 材料.代码.length)
        throw new Exception("Mach-O 写出器：入口偏移超出代码范围。");

    const 基址 = 材料.装载基址;
    const 是ARM64 = 材料.架构 == 架构类型.aarch64;
    const uint CPU类型 = 是ARM64 ? 0x0100000C : 0x01000007;
    const uint CPU子类型 = 是ARM64 ? 0 : 3;
    const ulong 页大小 = 是ARM64 ? 0x4000 : 0x1000;
    const uint 签名页指数 = 是ARM64 ? 14 : 12;
    const 导入数量 = 材料.导入表.length;
    const bool 有导入 = 导入数量 > 0;
    const ulong 桩长度 = 有导入 ? (是ARM64 ? 12 : 6) : 0;

    string[] 库名表;
    size_t[] 导入库序号;
    foreach (导入; 材料.导入表)
    {
        const 库名 = 导入.库.length > 0 ? 导入.库 : "/usr/lib/libSystem.B.dylib";
        size_t 序号 = size_t.max;
        foreach (k, 已录; 库名表)
        {
            if (已录 == 库名)
            {
                序号 = k + 1;
                break;
            }
        }
        if (序号 == size_t.max)
        {
            库名表 ~= 库名;
            序号 = 库名表.length;
        }
        导入库序号 ~= 序号;
    }
    if (库名表.length == 0)
        库名表 ~= "/usr/lib/libSystem.B.dylib";

    const uint 文本节数 = 有导入 ? 2 : 1;
    const uint 数据节数 = 有导入 ? 2 : 1;
    const uint 文本段命令大小 = 72 + 80 * 文本节数;
    const uint 数据段命令大小 = 72 + 80 * 数据节数;
    uint 命令总大小 = 72 + 文本段命令大小 + 数据段命令大小 + 72; // 四段
    命令总大小 += 48; // LC_DYLD_INFO_ONLY
    命令总大小 += 24; // LC_SYMTAB
    命令总大小 += 80; // LC_DYSYMTAB
    命令总大小 += 24; // LC_MAIN
    命令总大小 += 24; // LC_BUILD_VERSION
    foreach (库名; 库名表)
        命令总大小 += cast(uint)对齐向上(24 + 库名.length + 1, 8);
    if (是ARM64)
        命令总大小 += 16; // LC_CODE_SIGNATURE
    const uint 命令数 = 4 + 1 + cast(uint)库名表.length + 1 + 1 + (是ARM64 ? 1 : 0) + 2;

    const ulong 文本偏移 = 对齐向上(32 + 命令总大小, 16);
    const ulong 文本内容结束 = 有导入 ?
        对齐向上(文本偏移 + 材料.代码.length, 8) + 桩长度 * 导入数量 :
        文本偏移 + 材料.代码.length;
    const ulong 文本文件大小 = 对齐向上(文本内容结束 == 0 ? 1 : 文本内容结束, 页大小);
    const ulong 文本内存大小 = 文本文件大小;
    const ulong 桩偏移 = 有导入 ? 对齐向上(文本偏移 + 材料.代码.length, 8) : 0;

    auto 布局 = 构造数据区(材料);
    ubyte[] 数据初始 = 布局.字节.dup;
    const ulong 槽偏移 = 有导入 ? 对齐向上(数据初始.length, 8) : 0;
    const ulong 数据内容长 = 有导入 ? 槽偏移 + 导入数量 * 8 : 数据初始.length;
    const ulong 数据文件大小 = 对齐向上(数据内容长 == 0 ? 1 : 数据内容长, 页大小);
    const ulong 数据内存大小 = 对齐向上(数据文件大小 + 材料.保留内存, 页大小);

    const ulong 文本虚拟地址 = 基址;
    const ulong 代码虚拟地址 = 基址 + 文本偏移;
    const ulong 数据文件偏移 = 文本文件大小;
    const ulong 数据虚拟地址 = 文本虚拟地址 + 文本内存大小;
    const ulong 链接文件偏移 = 文本文件大小 + 数据文件大小;
    const ulong 链接虚拟地址 = 数据虚拟地址 + 数据内存大小;

    ubyte[] 绑定数据 = 生成绑定流(材料, 导入库序号, 槽偏移);
    const ulong 绑定文件偏移 = 有导入 ? 链接文件偏移 : 0;
    const ulong 绑定大小 = 绑定数据.length;

    auto 符号数据 = 生成MachO符号表(材料, 文本偏移, 数据文件偏移, 有导入);
    const ulong 符号表相对偏移 = 对齐向上(绑定大小, 8);
    const ulong 符号表文件偏移 = 链接文件偏移 + 符号表相对偏移;
    const ulong 字符串表相对偏移 = 符号表相对偏移 + 符号数据.符号表.length;
    const ulong 字符串表文件偏移 = 链接文件偏移 + 字符串表相对偏移;
    const ulong 字符串表大小 = 符号数据.字符串表.length;

    const string 标识符 = "com.yayan.image";
    ulong 签名文件偏移 = 0;
    ulong 签名大小 = 0;
    ulong 链接文件大小 = 字符串表相对偏移 + 字符串表大小;
    if (是ARM64)
    {
        const ulong 签名相对偏移 = 对齐向上(链接文件大小, 16);
        签名文件偏移 = 链接文件偏移 + 签名相对偏移;
        const ulong 代码限制 = 签名文件偏移;
        签名大小 = 签名总长度(代码限制, 签名页指数, 标识符);
        链接文件大小 = 签名相对偏移 + 签名大小;
    }
    const ulong 链接内存大小 = 链接文件大小 == 0 ? 0 : 对齐向上(链接文件大小, 页大小);

    字节缓冲 数据缓冲;
    数据缓冲.追加(数据初始);
    数据缓冲.补零到(数据内容长);

    修正地址表 地址表;
    地址表.格式名 = "Mach-O";
    地址表.函数地址.length = 材料.函数表.length;
    foreach (i, 函数; 材料.函数表)
        地址表.函数地址[i] = 代码虚拟地址 + 函数.偏移;
    地址表.文本地址.length = 布局.文本偏移.length;
    foreach (i, 偏移; 布局.文本偏移)
        地址表.文本地址[i] = 数据虚拟地址 + 偏移;
    地址表.全局地址.length = 布局.全局偏移.length;
    foreach (i, 偏移; 布局.全局偏移)
        地址表.全局地址[i] = 数据虚拟地址 + 偏移;
    地址表.外部导入地址.length = 导入数量;
    地址表.导入槽地址.length = 导入数量;
    foreach (i; 0 .. 导入数量)
    {
        地址表.外部导入地址[i] = 文本虚拟地址 + 桩偏移 + i * 桩长度;
        地址表.导入槽地址[i] = 数据虚拟地址 + 槽偏移 + i * 8;
    }

    ubyte[] 代码字节 = 材料.代码.dup;
    应用修正表(材料.修正表, 代码字节, 代码虚拟地址,
        数据缓冲.数据, 数据虚拟地址, 地址表);

    ubyte[] 桩数据;
    if (有导入)
    {
        foreach (i; 0 .. 导入数量)
        {
            const ulong 槽地址 = 数据虚拟地址 + 槽偏移 + i * 8;
            const ulong 桩地址 = 文本虚拟地址 + 桩偏移 + i * 桩长度;
            if (是ARM64)
            {
                字节缓冲 单桩;
                单桩.写u32(0x90000010); // adrp x16, #0
                单桩.写u32(0xF9400210); // ldr x16, [x16, #0]
                单桩.写u32(0xD61F0200); // br x16
                ubyte[] 片段 = 单桩.数据.dup;
                回填修正字段(片段, 0, 修正类型.导入槽装载, 桩地址, 槽地址, "Mach-O 桩");
                桩数据 ~= 片段;
            }
            else
            {
                字节缓冲 单桩;
                单桩.写u8(0xFF);
                单桩.写u8(0x25); // jmp qword ptr [rip+disp32]
                写入位移32(单桩, 桩地址 + 6, 槽地址);
                桩数据 ~= 单桩.数据;
            }
        }
    }

    字节缓冲 命令;
    写段命令(命令, "__PAGEZERO", 0, 基址, 0, 0, 0, 0, null);

    节表项[] 文本节;
    文本节 ~= 节表项("__text", "__TEXT", 文本虚拟地址 + 文本偏移,
        材料.代码.length, cast(uint)文本偏移, 4, 0x80000400);
    if (有导入)
        文本节 ~= 节表项("__stubs", "__TEXT", 文本虚拟地址 + 桩偏移,
            桩长度 * 导入数量, cast(uint)桩偏移, 是ARM64 ? 2 : 1, 0x80000400);
    写段命令(命令, "__TEXT", 文本虚拟地址, 文本内存大小, 0, 文本文件大小,
        7, 5, 文本节);

    节表项[] 数据节;
    数据节 ~= 节表项("__data", "__DATA", 数据虚拟地址, 数据初始.length,
        cast(uint)数据文件偏移, 3, 0);
    if (有导入)
        数据节 ~= 节表项("__got", "__DATA", 数据虚拟地址 + 槽偏移, 导入数量 * 8,
            cast(uint)(数据文件偏移 + 槽偏移), 3, 0x6);
    写段命令(命令, "__DATA", 数据虚拟地址, 数据内存大小, 数据文件偏移, 数据文件大小,
        3, 3, 数据节);

    写段命令(命令, "__LINKEDIT", 链接虚拟地址, 链接内存大小, 链接文件偏移, 链接文件大小,
        7, 1, null);

    // LC_DYLD_INFO_ONLY。
    命令.写u32(0x80000022);
    命令.写u32(48);
    命令.写u32(0);
    命令.写u32(0);
    命令.写u32(cast(uint)绑定文件偏移);
    命令.写u32(cast(uint)绑定大小);
    命令.写u32(0);
    命令.写u32(0);
    命令.写u32(0);
    命令.写u32(0);
    命令.写u32(0);
    命令.写u32(0);

    foreach (库名; 库名表)
    {
        const uint 单命令大小 = cast(uint)对齐向上(24 + 库名.length + 1, 8);
        命令.写u32(0xC); // LC_LOAD_DYLIB
        命令.写u32(单命令大小);
        命令.写u32(24); // name offset
        命令.写u32(2); // timestamp
        命令.写u32(0x00010000);
        命令.写u32(0x00010000);
        foreach (字符; 库名)
            命令.写u8(cast(ubyte)字符);
        命令.写u8(0);
        while (命令.数据.length % 8 != 0)
            命令.写u8(0);
    }

    // LC_SYMTAB。
    命令.写u32(0x2);
    命令.写u32(24);
    命令.写u32(cast(uint)符号表文件偏移);
    命令.写u32(cast(uint)符号数据.符号数);
    命令.写u32(cast(uint)字符串表文件偏移);
    命令.写u32(cast(uint)字符串表大小);

    // LC_DYSYMTAB。
    命令.写u32(0xB);
    命令.写u32(80);
    命令.写u32(0); // ilocalsym
    命令.写u32(cast(uint)符号数据.本地符号数);
    命令.写u32(cast(uint)符号数据.本地符号数); // iextdefsym
    命令.写u32(cast(uint)符号数据.外部符号数);
    命令.写u32(cast(uint)符号数据.符号数); // iundefsym
    命令.写u32(0); // nundefsym
    foreach (i; 0 .. 12)
        命令.写u32(0);

    // LC_MAIN。
    命令.写u32(0x80000028);
    命令.写u32(24);
    命令.写u64(文本偏移 + 材料.入口偏移);
    命令.写u64(0);

    // LC_BUILD_VERSION（macOS 11.0）。
    命令.写u32(0x32);
    命令.写u32(24);
    命令.写u32(1); // platform = MACOS
    命令.写u32(0x000B0000);
    命令.写u32(0x000B0000);
    命令.写u32(0);

    if (是ARM64)
    {
        命令.写u32(0x1D); // LC_CODE_SIGNATURE
        命令.写u32(16);
        命令.写u32(cast(uint)签名文件偏移);
        命令.写u32(cast(uint)签名大小);
    }
    if (命令.数据.length != 命令总大小)
        throw new Exception("Mach-O 写出器：装载命令大小计算错误。");

    字节缓冲 文件;
    文件.写u32(0xFEEDFACF);
    文件.写u32(CPU类型);
    文件.写u32(CPU子类型);
    文件.写u32(2); // MH_EXECUTE
    文件.写u32(命令数);
    文件.写u32(命令总大小);
    文件.写u32(0x00200085); // NOUNDEFS | DYLDLINK | TWOLEVEL | PIE
    文件.写u32(0);
    文件.追加(命令.数据);
    文件.补零到(文本偏移);
    文件.追加(代码字节);
    if (有导入)
    {
        文件.补零到(桩偏移);
        文件.追加(桩数据);
    }
    文件.补零到(文本文件大小);
    文件.追加(数据缓冲.数据);
    文件.补零到(数据文件偏移 + 数据文件大小);
    文件.追加(绑定数据);
    文件.补零到(链接文件偏移 + 符号表相对偏移);
    文件.追加(符号数据.符号表);
    文件.追加(符号数据.字符串表);
    if (是ARM64)
    {
        文件.补零到(签名文件偏移);
        const ulong 代码限制 = 文件.数据.length;
        auto 签名 = 生成签名(文件.数据, 代码限制, 签名页指数, 标识符);
        if (签名.length != 签名大小)
            throw new Exception("Mach-O 写出器：代码签名长度不一致。");
        文件.追加(签名);
    }
    return 文件.数据;
}

private struct 节表项
{
    string 节名;
    string 段名;
    ulong 地址;
    ulong 大小;
    uint 文件偏移;
    uint 对齐指数;
    uint 标志;
}

private void 写固定名称(ref 字节缓冲 缓冲, string 名, string 上下文)
{
    if (名.length > 16)
        throw new Exception(上下文 ~ "：名称超过 16 字节。");
    foreach (i; 0 .. 16)
        缓冲.写u8(i < 名.length ? cast(ubyte)名[i] : 0);
}

private void 写段命令(ref 字节缓冲 命令, string 名, ulong 虚拟地址, ulong 内存大小,
    ulong 文件偏移, ulong 文件大小, uint 最大权限, uint 初始权限, 节表项[] 节表)
{
    const uint 命令大小 = 72 + 80 * cast(uint)节表.length;
    命令.写u32(0x19); // LC_SEGMENT_64
    命令.写u32(命令大小);
    写固定名称(命令, 名, "Mach-O 段名");
    命令.写u64(虚拟地址);
    命令.写u64(内存大小);
    命令.写u64(文件偏移);
    命令.写u64(文件大小);
    命令.写u32(最大权限);
    命令.写u32(初始权限);
    命令.写u32(cast(uint)节表.length);
    命令.写u32(0);
    foreach (节; 节表)
    {
        写固定名称(命令, 节.节名, "Mach-O 节名");
        写固定名称(命令, 节.段名, "Mach-O 节段名");
        命令.写u64(节.地址);
        命令.写u64(节.大小);
        命令.写u32(节.文件偏移);
        命令.写u32(节.对齐指数);
        命令.写u32(0);
        命令.写u32(0);
        命令.写u32(节.标志);
        命令.写u32(0);
        命令.写u32(0);
        命令.写u32(0);
    }
}

private void 写入位移32(ref 字节缓冲 缓冲, ulong 下条指令地址, ulong 目标地址)
{
    const long 差值 = cast(long)(目标地址 - 下条指令地址);
    if (差值 < cast(long)int.min || 差值 > cast(long)int.max)
        throw new Exception("Mach-O 桩：相对位移超出范围。");
    缓冲.写u32(cast(uint)cast(int)差值);
}
