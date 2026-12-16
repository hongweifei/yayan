module 后端.格式.MachO;

import std.digest.sha : SHA256;

import 后端.映像.映像材料;
import 后端.格式.二进制;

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
    命令总大小 += 24; // LC_MAIN
    命令总大小 += 24; // LC_BUILD_VERSION
    foreach (库名; 库名表)
        命令总大小 += cast(uint)对齐向上(24 + 库名.length + 1, 8);
    if (是ARM64)
        命令总大小 += 16; // LC_CODE_SIGNATURE
    const uint 命令数 = 4 + 1 + cast(uint)库名表.length + 1 + 1 + (是ARM64 ? 1 : 0);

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
    if (有导入)
        绑定.写u8(0x00); // DONE

    const ulong 绑定文件偏移 = 有导入 ? 链接文件偏移 : 0;
    const ulong 绑定大小 = 绑定.数据.length;

    const string 标识符 = "com.yayan.image";
    ulong 签名文件偏移 = 0;
    ulong 签名大小 = 0;
    ulong 链接文件大小 = 绑定大小;
    if (是ARM64)
    {
        const ulong 签名相对偏移 = 对齐向上(绑定大小, 16);
        签名文件偏移 = 链接文件偏移 + 签名相对偏移;
        const ulong 代码限制 = 签名文件偏移;
        签名大小 = 签名总长度(代码限制, 签名页指数, 标识符);
        链接文件大小 = 签名相对偏移 + 签名大小;
    }
    const ulong 链接内存大小 = 链接文件大小 == 0 ? 0 : 对齐向上(链接文件大小, 页大小);

    字节缓冲 数据缓冲;
    数据缓冲.追加(数据初始);
    数据缓冲.补零到(数据内容长);

    ubyte[] 代码字节 = 材料.代码.dup;
    foreach (ref 修正; 材料.修正表)
    {
        检查修正组合(修正);
        const 字段长 = 修正字段大小(修正.类型);
        const 目标 = 解析目标(修正, 材料, 布局, 桩偏移, 槽偏移, 桩长度, 导入数量,
            代码虚拟地址, 数据虚拟地址, 文本虚拟地址);
        if (修正.区域 == 所在区域.代码)
        {
            检查范围(代码字节, 修正.偏移, 字段长, "Mach-O 代码修正");
            回填修正字段(代码字节, 修正.偏移, 修正.类型,
                代码虚拟地址 + 修正.偏移, 目标 + cast(ulong)修正.加数, "Mach-O 代码修正");
        }
        else
        {
            检查范围(数据缓冲.数据, 修正.偏移, 字段长, "Mach-O 数据修正");
            回填修正字段(数据缓冲.数据, 修正.偏移, 修正.类型,
                数据虚拟地址 + 修正.偏移, 目标 + cast(ulong)修正.加数, "Mach-O 数据修正");
        }
    }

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
    文件.追加(绑定.数据);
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

private void 写入位移32(ref 字节缓冲 缓冲, ulong 下条指令地址, ulong 目标地址)
{
    if (下条指令地址 > cast(ulong)long.max || 目标地址 > cast(ulong)long.max)
        throw new Exception("Mach-O 桩：位移地址超出范围。");
    const long 差值 = cast(long)目标地址 - cast(long)下条指令地址;
    if (差值 < cast(long)int.min || 差值 > cast(long)int.max)
        throw new Exception("Mach-O 桩：相对位移超出范围。");
    缓冲.写u32(cast(uint)cast(int)差值);
}

private ulong 解析目标(const ref 修正记录 修正, const ref 映像材料 材料,
    const ref 数据区布局 布局, ulong 桩偏移, ulong 槽偏移, ulong 桩长度, ulong 导入数量,
    ulong 代码虚拟地址, ulong 数据虚拟地址, ulong 文本虚拟地址)
{
    final switch (修正.目标)
    {
    case 目标种类.函数:
        if (修正.索引 >= 材料.函数表.length)
            throw new Exception("Mach-O 写出器：函数表索引越界。");
        return 代码虚拟地址 + 材料.函数表[cast(size_t)修正.索引].偏移;
    case 目标种类.文本:
        if (修正.索引 >= 布局.文本偏移.length)
            throw new Exception("Mach-O 写出器：文本表索引越界。");
        return 数据虚拟地址 + 布局.文本偏移[cast(size_t)修正.索引];
    case 目标种类.全局:
        if (修正.索引 >= 布局.全局偏移.length)
            throw new Exception("Mach-O 写出器：全局表索引越界。");
        return 数据虚拟地址 + 布局.全局偏移[cast(size_t)修正.索引];
    case 目标种类.外部导入:
        if (修正.索引 >= 导入数量)
            throw new Exception("Mach-O 写出器：导入表索引越界。");
        return 文本虚拟地址 + 桩偏移 + 修正.索引 * 桩长度;
    case 目标种类.导入槽:
        if (修正.索引 >= 导入数量)
            throw new Exception("Mach-O 写出器：导入表索引越界。");
        return 数据虚拟地址 + 槽偏移 + 修正.索引 * 8;
    }
}

private ulong 签名总长度(ulong 代码限制, uint 页指数, string 标识符)
{
    const ulong 页大小 = 1UL << 页指数;
    const ulong 页数 = (代码限制 + 页大小 - 1) / 页大小;
    const ulong 哈希偏移 = 88 + 标识符.length + 1;
    const ulong 目录长度 = 哈希偏移 + 页数 * 32;
    return 20 + 目录长度;
}

private ubyte[32] 计算SHA256(const(ubyte)[] 数据)
{
    SHA256 哈希;
    哈希.start();
    哈希.put(数据);
    return 哈希.finish();
}

private ubyte[] 生成签名(const(ubyte)[] 文件前缀, ulong 代码限制,
    uint 页指数, string 标识符)
{
    const ulong 页大小 = 1UL << 页指数;
    const ulong 页数 = (代码限制 + 页大小 - 1) / 页大小;
    const uint 标识符偏移 = 88;
    const uint 哈希偏移 = cast(uint)(标识符偏移 + 标识符.length + 1);
    const uint 目录长度 = cast(uint)(哈希偏移 + 页数 * 32);
    const uint 总长 = 20 + 目录长度;

    字节缓冲 目录;
    目录.写u32大端(0xFADE0C02); // CodeDirectory
    目录.写u32大端(目录长度);
    目录.写u32大端(0x20400);
    目录.写u32大端(0x2); // ad-hoc
    目录.写u32大端(哈希偏移);
    目录.写u32大端(标识符偏移);
    目录.写u32大端(0);
    目录.写u32大端(cast(uint)页数);
    目录.写u32大端(代码限制 <= uint.max ? cast(uint)代码限制 : 0);
    目录.写u8(32);
    目录.写u8(2); // SHA-256
    目录.写u8(0);
    目录.写u8(cast(ubyte)页指数);
    目录.写u32大端(0);
    目录.写u32大端(0);
    目录.写u32大端(0);
    目录.写u32大端(0);
    目录.写u64大端(代码限制);
    目录.写u64大端(0);
    目录.写u64大端(0);
    目录.写u64大端(0);
    foreach (字符; 标识符)
        目录.写u8(cast(ubyte)字符);
    目录.写u8(0);
    if (目录.数据.length != 哈希偏移)
        throw new Exception("Mach-O 签名：CodeDirectory 头长度错误。");

    foreach (i; 0 .. 页数)
    {
        const ulong 起点 = i * 页大小;
        ulong 长度 = 代码限制 - 起点;
        if (长度 > 页大小)
            长度 = 页大小;
        const 摘要 = 计算SHA256(文件前缀[cast(size_t)起点 .. cast(size_t)(起点 + 长度)]);
        foreach (值; 摘要)
            目录.写u8(值);
    }
    if (目录.数据.length != 目录长度)
        throw new Exception("Mach-O 签名：CodeDirectory 长度错误。");

    字节缓冲 块;
    块.写u32大端(0xFADE0CC0); // SuperBlob
    块.写u32大端(总长);
    块.写u32大端(1);
    块.写u32大端(0); // CSSLOT_CODEDIRECTORY
    块.写u32大端(20);
    块.追加(目录.数据);
    if (块.数据.length != 总长)
        throw new Exception("Mach-O 签名：SuperBlob 长度错误。");
    return 块.数据;
}
