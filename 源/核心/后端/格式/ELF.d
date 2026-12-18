module 后端.格式.ELF;

import 公共.目标模型 : 架构类型, 系统类型, 格式类型;
import 后端.接口.映像材料;
import 后端.格式.公共.字节缓冲;
import 后端.格式.公共.数据区;
import 后端.格式.公共.修正;
import 后端.格式.公共.符号表;
import 后端.格式.ELF实现.符号节 : ELF符号数据, 生成ELF符号表;
import 后端.格式.ELF实现.入口桩 : 是裸机系统, 入口桩长度, 生成入口桩;
import 后端.格式.ELF实现.动态表 : 安全加, 动态字符串表, 构造动态字符串表, 生成动态符号表,
    生成SysV哈希表, 生成重定位表, 生成动态表, 生成PLT表;

/// 写出 ELF64 可执行文件。
///
/// 无导入时保持静态 ET_EXEC 布局：三个程序头（可执行 PT_LOAD、可写 PT_LOAD、
/// 不可执行 PT_GNU_STACK），Linux 入口桩从内核入口栈取 argc/argv/envp 后调用映像入口
/// 并退出；裸机入口桩先设置栈指针再调用映像入口。
///
/// Linux 存在外部导入时生成动态 ET_EXEC：六个程序头（PT_PHDR、PT_INTERP、两个 PT_LOAD、
/// PT_DYNAMIC、PT_GNU_STACK），RW 数据段包含 GOT、动态字符串表、动态符号表、SysV 哈希表、
/// GLOB_DAT 重定位表与 .dynamic；每个导入在 RX 段末尾生成 16 字节 PLT 桩。
/// 裸机禁止外部导入，并支持 裸机堆偏移/裸机堆大小/裸机栈大小 描述的静态堆栈布局。
ubyte[] 写出ELF(ref const 映像材料 材料)
{
    if (材料.格式 != 格式类型.ELF64)
        throw new Exception("ELF 写出器：映像材料格式不是 ELF64。");
    if (材料.系统 != 系统类型.linux && 材料.系统 != 系统类型.baremetal)
        throw new Exception("ELF 写出器：仅支持 Linux 与裸机。");
    if (材料.入口偏移 >= 材料.代码.length)
        throw new Exception("ELF 写出器：入口偏移超出代码范围。");

    const bool 裸机 = 是裸机系统(材料);
    const bool 有导入 = 材料.导入表.length > 0;
    if (有导入 && (裸机 || 材料.系统 != 系统类型.linux))
        throw new Exception("ELF 写出器：裸机或非 Linux 目标禁止外部导入。");

    enum ulong 页大小 = 0x1000;
    const 基址 = 材料.装载基址;
    if ((基址 & (页大小 - 1)) != 0)
        throw new Exception("ELF 写出器：装载基址必须按页大小对齐。");
    const 机器 = 材料.架构 == 架构类型.x86_64 ? ushort(62) : ushort(183);
    const 是x86 = 材料.架构 == 架构类型.x86_64;
    const ulong 程序头数量 = 有导入 ? 6 : 3;
    const ulong 头表结束 = 64 + 程序头数量 * 56;

    const string 解释器路径 = 是x86 ?
        "/lib64/ld-linux-x86-64.so.2" : "/lib/ld-linux-aarch64.so.1";
    const ulong 解释器偏移 = 有导入 ? 对齐向上(头表结束, 8) : 0;
    const ulong 解释器长度 = 有导入 ? 解释器路径.length + 1 : 0;
    const ulong 桩偏移 = 有导入 ?
        对齐向上(解释器偏移 + 解释器长度, 16) : 对齐向上(头表结束, 16);
    const 桩长度 = 入口桩长度(材料);
    const ulong 代码偏移 = 对齐向上(桩偏移 + 桩长度, 16);
    const ulong 代码结束 = 安全加(代码偏移, 材料.代码.length, "ELF 代码末尾");
    const ulong PLT偏移 = 有导入 ? 对齐向上(代码结束, 16) : 0;
    const ulong PLT大小 = 有导入 ? 材料.导入表.length * 16 : 0;
    const ulong 可执行结束 = 有导入 ? 安全加(PLT偏移, PLT大小, "ELF PLT 末尾") : 代码结束;
    const ulong 数据偏移 = 对齐向上(可执行结束, 页大小);
    const ulong 代码虚拟地址 = 安全加(基址, 代码偏移, "ELF 代码虚拟地址");
    const ulong 入口虚拟地址 = 安全加(代码虚拟地址, 材料.入口偏移, "ELF 入口虚拟地址");
    const ulong 数据虚拟地址 = 安全加(基址, 数据偏移, "ELF 数据虚拟地址");

    auto 布局 = 构造数据区(材料);
    const ulong 数据初始长度 = 布局.字节.length;

    // 动态链接所需的库列表、字符串表与表大小。
    string[] 库表;
    ulong[] 符号名偏移;
    ulong[] 库名偏移;
    ubyte[] dynstr数据;
    if (有导入)
    {
        auto 动态字符串 = 构造动态字符串表(材料);
        库表 = 动态字符串.库表;
        符号名偏移 = 动态字符串.符号名偏移;
        库名偏移 = 动态字符串.库名偏移;
        dynstr数据 = 动态字符串.数据;
    }

    const ulong got本地偏移 = 有导入 ? 对齐向上(数据初始长度, 8) : 0;
    const ulong 动态符号数 = 材料.导入表.length + 1;
    const ulong 桶数 = 动态符号数;
    const ulong dynstr大小 = dynstr数据.length;
    const ulong dynsym大小 = 动态符号数 * 24;
    const ulong hash大小 = 8 + 桶数 * 4 + 动态符号数 * 4;
    const ulong rela大小 = 材料.导入表.length * 24;
    const ulong 动态项数量 = 库表.length + 10;
    const ulong dynamic大小 = 动态项数量 * 16;

    ulong dynstr本地偏移 = 0;
    ulong dynsym本地偏移 = 0;
    ulong hash本地偏移 = 0;
    ulong rela本地偏移 = 0;
    ulong dynamic本地偏移 = 0;
    ulong 数据文件大小 = 数据初始长度;
    if (有导入)
    {
        ulong 游标 = 安全加(got本地偏移, 材料.导入表.length * 8, "ELF GOT 末尾");
        dynstr本地偏移 = 游标;
        游标 = 安全加(游标, dynstr大小, "ELF 动态字符串表");
        游标 = 对齐向上(游标, 8);
        dynsym本地偏移 = 游标;
        游标 = 安全加(游标, dynsym大小, "ELF 动态符号表");
        游标 = 对齐向上(游标, 8);
        hash本地偏移 = 游标;
        游标 = 安全加(游标, hash大小, "ELF 哈希表");
        游标 = 对齐向上(游标, 8);
        rela本地偏移 = 游标;
        游标 = 安全加(游标, rela大小, "ELF 重定位表");
        游标 = 对齐向上(游标, 8);
        dynamic本地偏移 = 游标;
        游标 = 安全加(游标, dynamic大小, "ELF 动态表");
        数据文件大小 = 游标;
    }

    // 裸机堆/栈布局与可写段内存末尾、栈顶地址计算。
    ulong 数据内存大小 = 0;
    ulong 栈顶地址 = 0;
    const bool 有裸机字段 = 材料.裸机堆偏移 != 0 || 材料.裸机堆大小 != 0 ||
        材料.裸机栈大小 != 0;
    if (有裸机字段 && !裸机)
        throw new Exception("ELF 写出器：裸机堆/栈字段只能用于裸机系统。");
    if (裸机)
    {
        const ulong 数据末尾相对 = 安全加(数据偏移, 数据文件大小, "ELF 数据文件末尾");
        if (有裸机字段)
        {
            if (材料.裸机堆大小 == 0)
                throw new Exception("ELF 写出器：设置裸机堆字段时裸机堆大小必须大于零。");
            if (材料.裸机堆偏移 == 0 || 材料.裸机栈大小 == 0)
                throw new Exception("ELF 写出器：裸机堆偏移与裸机栈大小必须非零。");
            if (材料.裸机堆大小 < 页大小)
                throw new Exception("ELF 写出器：裸机堆大小至少为一页。");
            if (数据末尾相对 > 材料.裸机堆偏移)
                throw new Exception("ELF 写出器：文件数据末尾不得越过裸机堆区起点。");
            const ulong 堆末尾相对 = 安全加(材料.裸机堆偏移, 材料.裸机堆大小,
                "ELF 裸机堆区末尾");
            const ulong 栈末尾相对 = 安全加(堆末尾相对, 材料.裸机栈大小,
                "ELF 裸机栈区末尾");
            const ulong 栈末尾地址 = 安全加(基址, 栈末尾相对, "ELF 裸机栈顶地址");
            const ulong 保留末尾相对 = 安全加(数据末尾相对, 材料.保留内存,
                "ELF 裸机保留内存末尾");
            const ulong 内存末尾相对 = 栈末尾相对 > 保留末尾相对 ?
                栈末尾相对 : 保留末尾相对;
            数据内存大小 = 内存末尾相对 - 数据偏移;
            if (材料.栈顶偏移 != 0)
                栈顶地址 = 安全加(基址, 材料.栈顶偏移, "ELF 裸机显式栈顶地址");
            else
                栈顶地址 = 栈末尾地址;
        }
        else
        {
            数据内存大小 = 安全加(数据文件大小, 材料.保留内存, "ELF 裸机数据内存大小");
            ulong 默认栈顶偏移 = 材料.栈顶偏移;
            if (默认栈顶偏移 == 0)
                默认栈顶偏移 = 安全加(数据偏移, 数据内存大小, "ELF 裸机默认栈顶偏移");
            栈顶地址 = 安全加(基址, 默认栈顶偏移, "ELF 裸机栈顶地址");
        }
        if ((栈顶地址 & 15) != 0)
            throw new Exception("ELF 写出器：裸机栈顶地址必须 16 字节对齐。");
    }
    else
    {
        数据内存大小 = 安全加(数据文件大小, 材料.保留内存, "ELF 数据内存大小");
    }

    // 数据段字节：用户数据、GOT（初始零）、动态表。
    ubyte[] 数据段字节 = new ubyte[cast(size_t)数据文件大小];
    foreach (i, 值; 布局.字节)
        数据段字节[i] = 值;

    const ulong 槽基础虚拟地址 = 有导入 ?
        安全加(数据虚拟地址, got本地偏移, "ELF GOT 虚拟地址") : 0;
    const ulong dynstr虚拟地址 = 有导入 ?
        安全加(数据虚拟地址, dynstr本地偏移, "ELF 动态字符串表虚拟地址") : 0;
    const ulong dynsym虚拟地址 = 有导入 ?
        安全加(数据虚拟地址, dynsym本地偏移, "ELF 动态符号表虚拟地址") : 0;
    const ulong hash虚拟地址 = 有导入 ?
        安全加(数据虚拟地址, hash本地偏移, "ELF 哈希表虚拟地址") : 0;
    const ulong rela虚拟地址 = 有导入 ?
        安全加(数据虚拟地址, rela本地偏移, "ELF 重定位表虚拟地址") : 0;
    const ulong dynamic虚拟地址 = 有导入 ?
        安全加(数据虚拟地址, dynamic本地偏移, "ELF 动态表虚拟地址") : 0;

    ubyte[] PLT字节;
    if (有导入)
    {
        // GOT 槽初始全零。
        foreach (i; 0 .. 材料.导入表.length)
            写u64到(数据段字节, got本地偏移 + i * 8, 0, "ELF GOT 初始化");

        复制切片(数据段字节, dynstr本地偏移, dynstr数据, "ELF 动态字符串表");

        auto 动态符号表数据 = 生成动态符号表(符号名偏移);
        if (动态符号表数据.length != dynsym大小)
            throw new Exception("ELF 写出器：动态符号表大小不一致。");
        复制切片(数据段字节, dynsym本地偏移, 动态符号表数据, "ELF 动态符号表");

        auto 哈希表数据 = 生成SysV哈希表(材料, 桶数, 动态符号数);
        if (哈希表数据.length != hash大小)
            throw new Exception("ELF 写出器：SysV 哈希表大小不一致。");
        复制切片(数据段字节, hash本地偏移, 哈希表数据, "ELF 哈希表");

        auto 重定位表数据 = 生成重定位表(材料, 槽基础虚拟地址, 是x86);
        if (重定位表数据.length != rela大小)
            throw new Exception("ELF 写出器：重定位表大小不一致。");
        复制切片(数据段字节, rela本地偏移, 重定位表数据, "ELF 重定位表");

        auto 动态表数据 = 生成动态表(库名偏移, hash虚拟地址, dynstr虚拟地址,
            dynsym虚拟地址, dynstr大小, rela虚拟地址, rela大小);
        if (动态表数据.length != dynamic大小)
            throw new Exception("ELF 写出器：动态表大小不一致。");
        复制切片(数据段字节, dynamic本地偏移, 动态表数据, "ELF 动态表");

        PLT字节 = 生成PLT表(材料, 是x86, 基址, PLT偏移, 槽基础虚拟地址);
    }

    // 入口桩。
    const 桩字节 = 生成入口桩(材料, 基址, 桩偏移, 入口虚拟地址, 栈顶地址);
    if (桩字节.length != 桩长度)
        throw new Exception("ELF 写出器：入口桩长度不一致。");

    // 代码修正与数据修正。数据修正作用在完整数据段字节上，偏移相对数据区起点。
    修正地址表 地址表;
    地址表.格式名 = "ELF";
    地址表.外部导入越界消息 = "ELF 写出器：外部导入修正索引越界或无导入表。";
    地址表.导入槽越界消息 = "ELF 写出器：导入槽修正索引越界或无导入表。";
    地址表.函数地址.length = 材料.函数表.length;
    foreach (i, 函数; 材料.函数表)
        地址表.函数地址[i] = 代码虚拟地址 + 函数.偏移;
    地址表.文本地址.length = 布局.文本偏移.length;
    foreach (i, 偏移; 布局.文本偏移)
        地址表.文本地址[i] = 数据虚拟地址 + 偏移;
    地址表.全局地址.length = 布局.全局偏移.length;
    foreach (i, 偏移; 布局.全局偏移)
        地址表.全局地址[i] = 数据虚拟地址 + 偏移;
    const ulong PLT基础虚拟地址 = PLT偏移 > 0 ?
        安全加(基址, PLT偏移, "ELF PLT 基址") : 0;
    地址表.外部导入地址.length = 有导入 ? 材料.导入表.length : 0;
    foreach (i; 0 .. 地址表.外部导入地址.length)
        地址表.外部导入地址[i] = PLT基础虚拟地址 + i * 16;
    地址表.导入槽地址.length = 有导入 ? 材料.导入表.length : 0;
    foreach (i; 0 .. 地址表.导入槽地址.length)
        地址表.导入槽地址[i] = 槽基础虚拟地址 + i * 8;

    ubyte[] 代码字节 = 材料.代码.dup;
    应用修正表(材料.修正表, 代码字节, 代码虚拟地址,
        数据段字节, 数据虚拟地址, 地址表);

    // 节区符号与节名字符串表；节区头表位于文件末尾，不进入任何 PT_LOAD。
    auto 符号数据 = 生成ELF符号表(材料, 代码虚拟地址);
    字符串表 节名表 = 字符串表.构造(true);
    const ulong 文本节名偏移 = 节名表.添加(".text");
    const ulong 数据节名偏移 = 节名表.添加(".data");
    const ulong 符号节名偏移 = 节名表.添加(".symtab");
    const ulong 字符串节名偏移 = 节名表.添加(".strtab");
    const ulong 节名节名偏移 = 节名表.添加(".shstrtab");

    // 组装文件。
    字节缓冲 文件;
    文件.写u8(0x7F);
    文件.写u8('E');
    文件.写u8('L');
    文件.写u8('F');
    文件.写u8(2); // ELFCLASS64
    文件.写u8(1); // ELFDATA2LSB
    文件.写u8(1); // EV_CURRENT
    文件.写u8(0); // ELFOSABI_SYSV
    文件.写零(8);
    文件.写u16(2); // ET_EXEC
    文件.写u16(机器);
    文件.写u32(1);
    文件.写u64(安全加(基址, 桩偏移, "ELF 入口桩地址")); // e_entry
    文件.写u64(64); // e_phoff
    文件.写u64(0); // e_shoff
    文件.写u32(0); // e_flags
    文件.写u16(64); // e_ehsize
    文件.写u16(56); // e_phentsize
    文件.写u16(cast(ushort)程序头数量);
    文件.写u16(64); // e_shentsize
    文件.写u16(0); // e_shnum
    文件.写u16(0); // e_shstrndx

    if (有导入)
    {
        // PT_PHDR 覆盖程序头表。
        写程序头(文件, 6, 4, 64, 安全加(基址, 64, "ELF 程序头虚拟地址"),
            安全加(基址, 64, "ELF 程序头虚拟地址"), 程序头数量 * 56,
            程序头数量 * 56, 8);
        写程序头(文件, 3, 4, 解释器偏移, 安全加(基址, 解释器偏移, "ELF 解释器虚拟地址"),
            安全加(基址, 解释器偏移, "ELF 解释器虚拟地址"), 解释器长度, 解释器长度, 1);
    }
    写程序头(文件, 1, 5, 0, 基址, 基址, 可执行结束, 可执行结束, 页大小);
    写程序头(文件, 1, 6, 数据偏移, 数据虚拟地址, 数据虚拟地址,
        数据文件大小, 数据内存大小, 页大小);
    if (有导入)
    {
        写程序头(文件, 2, 6, 数据偏移 + dynamic本地偏移, dynamic虚拟地址,
            dynamic虚拟地址, dynamic大小, dynamic大小, 8);
    }
    写程序头(文件, 0x6474E551, 6, 0, 0, 0, 0, 0, 16); // PT_GNU_STACK 不可执行

    if (有导入)
    {
        文件.补零到(解释器偏移);
        foreach (字符; 解释器路径)
            文件.写u8(cast(ubyte)字符);
        文件.写u8(0);
    }
    文件.补零到(桩偏移);
    文件.追加(桩字节);
    文件.补零到(代码偏移);
    文件.追加(代码字节);
    if (有导入)
    {
        文件.补零到(PLT偏移);
        文件.追加(PLT字节);
    }
    文件.补零到(数据偏移);
    文件.追加(数据段字节);

    // 文件末尾追加符号表、字符串表、节名字符串表与节区头表。
    文件.对齐到(8);
    const ulong 符号表文件偏移 = 文件.数据.length;
    文件.追加(符号数据.符号表);
    const ulong 字符串表文件偏移 = 文件.数据.length;
    文件.追加(符号数据.字符串表);
    const ulong 节名称文件偏移 = 文件.数据.length;
    文件.追加(节名表.数据);
    文件.对齐到(8);
    const ulong 节区头表偏移 = 文件.数据.length;

    节区头定义[] 节区头表;
    节区头表 ~= 节区头定义("", 0, 0, 0, 0, 0, 0, 0, 0, 0);
    节区头表 ~= 节区头定义(".text", 1, 0x6, 代码虚拟地址, 代码偏移,
        材料.代码.length, 0, 0, 16, 0);
    节区头表 ~= 节区头定义(".data", 1, 0x3, 数据虚拟地址, 数据偏移,
        数据文件大小, 0, 0, 8, 0);
    节区头表 ~= 节区头定义(".symtab", 2, 0, 0, 符号表文件偏移,
        符号数据.符号表.length, 4, cast(uint)符号数据.首非本地符号, 8, 24);
    节区头表 ~= 节区头定义(".strtab", 3, 0, 0, 字符串表文件偏移,
        符号数据.字符串表.length, 0, 0, 1, 0);
    节区头表 ~= 节区头定义(".shstrtab", 3, 0, 0, 节名称文件偏移,
        节名表.数据.length, 0, 0, 1, 0);
    const ulong[] 节名偏移表 = [
        0, 文本节名偏移, 数据节名偏移, 符号节名偏移, 字符串节名偏移, 节名节名偏移,
    ];
    foreach (i, 节; 节区头表)
        写节区头(文件, 节, 节名偏移表[i]);

    写u64到(文件.数据, 40, 节区头表偏移, "ELF 节区头表偏移");
    写u16到(文件.数据, 60, cast(ushort)节区头表.length, "ELF 节区数量");
    写u16到(文件.数据, 62, 5, "ELF 节名表索引");
    return 文件.数据;
}

private void 复制切片(ref ubyte[] 目标, ulong 偏移, const(ubyte)[] 片段, string 上下文)
{
    检查范围(目标, 偏移, 片段.length, 上下文);
    foreach (i, 值; 片段)
        目标[cast(size_t)偏移 + i] = 值;
}

private struct 节区头定义
{
    string 名称;
    uint 类型;
    ulong 标志;
    ulong 地址;
    ulong 偏移;
    ulong 大小;
    uint 链接;
    uint 信息;
    ulong 对齐;
    ulong 项大小;
}

private void 写节区头(ref 字节缓冲 文件, const ref 节区头定义 节, ulong 名称偏移)
{
    文件.写u32(cast(uint)名称偏移);
    文件.写u32(节.类型);
    文件.写u64(节.标志);
    文件.写u64(节.地址);
    文件.写u64(节.偏移);
    文件.写u64(节.大小);
    文件.写u32(节.链接);
    文件.写u32(节.信息);
    文件.写u64(节.对齐);
    文件.写u64(节.项大小);
}

private void 写程序头(ref 字节缓冲 文件, uint 类型, uint 权限, ulong 偏移,
    ulong 虚拟地址, ulong 物理地址, ulong 文件大小, ulong 内存大小, ulong 对齐)
{
    文件.写u32(类型);
    文件.写u32(权限);
    文件.写u64(偏移);
    文件.写u64(虚拟地址);
    文件.写u64(物理地址);
    文件.写u64(文件大小);
    文件.写u64(内存大小);
    文件.写u64(对齐);
}
