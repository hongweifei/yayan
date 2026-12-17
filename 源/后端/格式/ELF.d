module 后端.格式.ELF;

import 后端.映像.映像材料;
import 后端.格式.二进制;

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

    const bool 裸机 = 是裸机(材料);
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
        foreach (导入; 材料.导入表)
        {
            if (导入.名称.length == 0)
                throw new Exception("ELF 写出器：外部导入名称不能为空。");
            const 库名 = 导入.库.length > 0 ? 导入.库 : "libc.so.6";
            bool 已存在 = false;
            foreach (已有; 库表)
            {
                if (已有 == 库名)
                {
                    已存在 = true;
                    break;
                }
            }
            if (!已存在)
                库表 ~= 库名;
        }

        字节缓冲 动态字符串;
        动态字符串.写u8(0);
        size_t[string] 字符串索引;
        符号名偏移.length = 材料.导入表.length;
        foreach (i, 导入; 材料.导入表)
            符号名偏移[i] = 添加动态字符串(动态字符串, 字符串索引, 导入.名称);
        库名偏移.length = 库表.length;
        foreach (i, 库名; 库表)
            库名偏移[i] = 添加动态字符串(动态字符串, 字符串索引, 库名);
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

        // 动态符号表：项 0 为空，其后为未定义全局函数符号。
        字节缓冲 动态符号表;
        动态符号表.写零(24);
        foreach (i; 0 .. 材料.导入表.length)
        {
            动态符号表.写u32(cast(uint)符号名偏移[i]);
            动态符号表.写u8(0x12); // STB_GLOBAL | STT_FUNC
            动态符号表.写u8(0);
            动态符号表.写u16(0); // SHN_UNDEF
            动态符号表.写u64(0);
            动态符号表.写u64(0);
        }
        if (动态符号表.数据.length != dynsym大小)
            throw new Exception("ELF 写出器：动态符号表大小不一致。");
        复制切片(数据段字节, dynsym本地偏移, 动态符号表.数据, "ELF 动态符号表");

        // SysV 哈希表。
        uint[] 桶 = new uint[cast(size_t)桶数];
        uint[] 链 = new uint[cast(size_t)动态符号数];
        foreach (i, 导入; 材料.导入表)
        {
            const uint 符号序号 = cast(uint)(i + 1);
            const uint 桶序号 = cast(uint)(ELF符号哈希(导入.名称) % 桶数);
            链[符号序号] = 桶[桶序号];
            桶[桶序号] = 符号序号;
        }
        字节缓冲 哈希表;
        哈希表.写u32(cast(uint)桶数);
        哈希表.写u32(cast(uint)动态符号数);
        foreach (值; 桶)
            哈希表.写u32(值);
        foreach (值; 链)
            哈希表.写u32(值);
        if (哈希表.数据.length != hash大小)
            throw new Exception("ELF 写出器：SysV 哈希表大小不一致。");
        复制切片(数据段字节, hash本地偏移, 哈希表.数据, "ELF 哈希表");

        // GLOB_DAT 重定位表：每个 GOT 槽一项，立即由装载器解析。
        字节缓冲 重定位表;
        const uint 重定位类型 = 是x86 ? 6u : 1025u;
        foreach (i; 0 .. 材料.导入表.length)
        {
            const ulong 槽地址 = 安全加(槽基础虚拟地址, cast(ulong)i * 8,
                "ELF GOT 槽虚拟地址");
            const ulong 信息 = (cast(ulong)(i + 1) << 32) | cast(ulong)重定位类型;
            重定位表.写u64(槽地址);
            重定位表.写u64(信息);
            重定位表.写u64(0);
        }
        if (重定位表.数据.length != rela大小)
            throw new Exception("ELF 写出器：重定位表大小不一致。");
        复制切片(数据段字节, rela本地偏移, 重定位表.数据, "ELF 重定位表");

        // .dynamic 表，所有地址均为最终虚拟地址。
        字节缓冲 动态表;
        foreach (i, 库名; 库表)
            写动态项(动态表, 1, 库名偏移[i]); // DT_NEEDED
        写动态项(动态表, 4, hash虚拟地址); // DT_HASH
        写动态项(动态表, 5, dynstr虚拟地址); // DT_STRTAB
        写动态项(动态表, 6, dynsym虚拟地址); // DT_SYMTAB
        写动态项(动态表, 10, dynstr大小); // DT_STRSZ
        写动态项(动态表, 11, 24); // DT_SYMENT
        写动态项(动态表, 7, rela虚拟地址); // DT_RELA
        写动态项(动态表, 8, rela大小); // DT_RELASZ
        写动态项(动态表, 9, 24); // DT_RELAENT
        写动态项(动态表, 21, 0); // DT_DEBUG（RW 可写）
        写动态项(动态表, 0, 0); // DT_NULL
        if (动态表.数据.length != dynamic大小)
            throw new Exception("ELF 写出器：动态表大小不一致。");
        复制切片(数据段字节, dynamic本地偏移, 动态表.数据, "ELF 动态表");

        // PLT 桩位于 RX 段末尾，每项 16 字节对齐。
        PLT字节 = new ubyte[cast(size_t)PLT大小];
        foreach (i; 0 .. 材料.导入表.length)
        {
            const ulong 槽地址 = 安全加(槽基础虚拟地址, cast(ulong)i * 8,
                "ELF GOT 槽虚拟地址");
            const ulong 桩地址 = 安全加(安全加(基址, PLT偏移, "ELF PLT 基址"),
                cast(ulong)i * 16, "ELF PLT 桩地址");
            const size_t 桩局部 = cast(size_t)(i * 16);
            if (是x86)
            {
                PLT字节[桩局部] = 0xFF;
                PLT字节[桩局部 + 1] = 0x25; // jmp qword ptr [rip+disp32]
                回填修正字段(PLT字节, cast(ulong)桩局部 + 2,
                    修正类型.导入槽相对32位, 桩地址 + 2, 槽地址, "ELF PLT 桩");
                foreach (k; 6 .. 16)
                    PLT字节[桩局部 + k] = 0x90; // NOP 对齐
            }
            else
            {
                字节缓冲 单桩;
                单桩.写u32(0x90000010); // adrp x16, #0
                单桩.写u32(0xF9400210); // ldr x16, [x16, #0]
                单桩.写u32(0xD61F0200); // br x16
                单桩.写u32(0xD503201F); // nop
                ubyte[] 片段 = 单桩.数据.dup;
                回填修正字段(片段, 0, 修正类型.导入槽装载, 桩地址, 槽地址, "ELF PLT 桩");
                foreach (k; 0 .. 16)
                    PLT字节[桩局部 + k] = 片段[k];
            }
        }
    }

    // 入口桩。
    const 桩字节 = 生成入口桩(材料, 基址, 桩偏移, 入口虚拟地址, 栈顶地址);
    if (桩字节.length != 桩长度)
        throw new Exception("ELF 写出器：入口桩长度不一致。");

    // 代码修正与数据修正。数据修正作用在完整数据段字节上，偏移相对数据区起点。
    ubyte[] 代码字节 = 材料.代码.dup;
    foreach (ref 修正; 材料.修正表)
    {
        检查修正组合(修正);
        const 字段长 = 修正字段大小(修正.类型);
        const 目标 = 解析目标(修正, 材料, 布局, 数据虚拟地址, 代码虚拟地址,
            槽基础虚拟地址, PLT偏移 > 0 ? 安全加(基址, PLT偏移, "ELF PLT 基址") : 0,
            有导入);
        if (修正.区域 == 所在区域.代码)
        {
            检查范围(代码字节, 修正.偏移, 字段长, "ELF 代码修正");
            回填修正字段(代码字节, 修正.偏移, 修正.类型,
                代码虚拟地址 + 修正.偏移, 目标 + cast(ulong)修正.加数, "ELF 代码修正");
        }
        else
        {
            检查范围(数据段字节, 修正.偏移, 字段长, "ELF 数据修正");
            回填修正字段(数据段字节, 修正.偏移, 修正.类型,
                数据虚拟地址 + 修正.偏移, 目标 + cast(ulong)修正.加数, "ELF 数据修正");
        }
    }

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
    return 文件.数据;
}

private ulong 安全加(ulong 甲, ulong 乙, string 上下文)
{
    if (甲 > ulong.max - 乙)
        throw new Exception("ELF 写出器：" ~ 上下文 ~ "溢出。");
    return 甲 + 乙;
}

private void 写动态项(ref 字节缓冲 表, ulong 标签, ulong 值)
{
    表.写u64(标签);
    表.写u64(值);
}

private void 复制切片(ref ubyte[] 目标, ulong 偏移, const(ubyte)[] 片段, string 上下文)
{
    检查范围(目标, 偏移, 片段.length, 上下文);
    foreach (i, 值; 片段)
        目标[cast(size_t)偏移 + i] = 值;
}

private ulong 添加动态字符串(ref 字节缓冲 缓冲, ref size_t[string] 索引表, string 文本)
{
    if (auto 已有 = 文本 in 索引表)
        return cast(ulong)*已有;
    const 偏移 = cast(ulong)缓冲.数据.length;
    foreach (字符; 文本)
        缓冲.写u8(cast(ubyte)字符);
    缓冲.写u8(0);
    索引表[文本] = cast(size_t)偏移;
    return 偏移;
}

private ulong ELF符号哈希(string 名)
{
    ulong 哈希值 = 0;
    foreach (字符; 名)
    {
        哈希值 = (哈希值 << 4) + cast(ubyte)字符;
        const 高位 = 哈希值 & 0xF0000000UL;
        if (高位 != 0)
            哈希值 ^= 高位 >> 24;
        哈希值 &= ~高位;
    }
    return 哈希值 & 0xFFFFFFFFUL;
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

private bool 是裸机(const ref 映像材料 材料)
{
    return 材料.裸机 || 材料.系统 == 系统类型.baremetal;
}

private ulong 入口桩长度(const ref 映像材料 材料)
{
    if (材料.架构 == 架构类型.x86_64)
        return 是裸机(材料) ? 48 : 32;
    return 28;
}

private ubyte[] 生成入口桩(const ref 映像材料 材料, ulong 基址, ulong 桩偏移,
    ulong 入口地址, ulong 栈顶地址)
{
    字节缓冲 桩;
    if (是裸机(材料))
    {
        if (材料.架构 == 架构类型.x86_64)
        {
            // Limine 进入 64 位模式时 CR4.OSFXSR 可能未置位：先启用 x87+SSE 并清 EM/TS。
            桩.写u8(0xFA); // cli
            桩.写u8(0x0F); 桩.写u8(0x20); 桩.写u8(0xC0); // mov rax, cr0
            桩.写u8(0x48); 桩.写u8(0x25); 桩.写u8(0xF3); 桩.写u8(0xFF);
            桩.写u8(0xFF); 桩.写u8(0xFF); // and rax, ~(EM|TS)
            桩.写u8(0x48); 桩.写u8(0x83); 桩.写u8(0xC8); 桩.写u8(0x02); // or rax, MP
            桩.写u8(0x0F); 桩.写u8(0x22); 桩.写u8(0xC0); // mov cr0, rax
            桩.写u8(0x0F); 桩.写u8(0x20); 桩.写u8(0xE0); // mov rax, cr4
            桩.写u8(0x48); 桩.写u8(0x0D); 桩.写u8(0x00); 桩.写u8(0x06);
            桩.写u8(0x00); 桩.写u8(0x00); // or rax, OSFXSR | OSXMMEXCPT
            桩.写u8(0x0F); 桩.写u8(0x22); 桩.写u8(0xE0); // mov cr4, rax
            桩.写u8(0xDB); 桩.写u8(0xE3); // fninit
            桩.写u8(0x48);
            桩.写u8(0xBC);
            桩.写u64(栈顶地址); // mov rsp, imm64
            桩.写u8(0xE8);
            写入相对32(桩, 基址 + 桩偏移 + 桩.数据.length + 4, 入口地址);
            桩.写u8(0xEB);
            桩.写u8(0xFE); // jmp $
        }
        else
        {
            foreach (i; 0 .. 4)
            {
                const uint 片段 = cast(uint)((栈顶地址 >> (16 * i)) & 0xFFFF);
                const uint 基码 = i == 0 ? 0xD2800000u : (0xF2800000u | (cast(uint)i << 21));
                桩.写u32(基码 | (片段 << 5) | 16); // MOVZ/MOVK X16
            }
            桩.写u32(0x9100021F); // mov sp, x16
            写入分支(桩, 基址 + 桩偏移 + 桩.数据.length, 入口地址);
            桩.写u32(0x14000000); // b .
        }
        return 桩.数据;
    }

    if (材料.架构 == 架构类型.x86_64)
    {
        // Linux x86_64 内核入口：rsp -> argc, argv, envp。
        桩.写u8(0x48); 桩.写u8(0x8B); 桩.写u8(0x3C); 桩.写u8(0x24); // mov rdi, [rsp]
        桩.写u8(0x48); 桩.写u8(0x8D); 桩.写u8(0x74); 桩.写u8(0x24); 桩.写u8(0x08); // lea rsi, [rsp+8]
        桩.写u8(0x48); 桩.写u8(0x8D); 桩.写u8(0x54); 桩.写u8(0xFE); 桩.写u8(0x08); // lea rdx, [rsi+rdi*8+8]
        桩.写u8(0x48); 桩.写u8(0x83); 桩.写u8(0xE4); 桩.写u8(0xF0); // and rsp, -16
        桩.写u8(0xE8);
        写入相对32(桩, 基址 + 桩偏移 + 桩.数据.length + 4, 入口地址);
        桩.写u8(0x89); 桩.写u8(0xC7); // mov edi, eax
        桩.写u8(0xB8); 桩.写u32(60); // mov eax, 60
        桩.写u8(0x0F); 桩.写u8(0x05); // syscall
    }
    else
    {
        // Linux AArch64：sp -> argc, argv, envp；x0/x1/x2 传入，结束后 x8=93 退出。
        桩.写u32(0xF94003E0); // ldr x0, [sp]
        桩.写u32(0x910023E1); // add x1, sp, #8
        桩.写u32(0x8B000C22); // add x2, x1, x0, lsl #3
        桩.写u32(0x91002042); // add x2, x2, #8
        写入分支(桩, 基址 + 桩偏移 + 桩.数据.length, 入口地址);
        桩.写u32(0xD2800BA8); // mov x8, #93
        桩.写u32(0xD4000001); // svc #0
    }
    return 桩.数据;
}

private void 写入相对32(ref 字节缓冲 桩, ulong 下条指令地址, ulong 目标地址)
{
    const long 差值 = cast(long)(目标地址 - 下条指令地址);
    if (差值 < cast(long)int.min || 差值 > cast(long)int.max)
        throw new Exception("ELF 入口桩：相对调用位移超出范围。");
    桩.写u32(cast(uint)cast(int)差值);
}

private void 写入分支(ref 字节缓冲 桩, ulong 指令地址, ulong 目标地址)
{
    const long 差值 = cast(long)(目标地址 - 指令地址);
    if ((差值 & 3) != 0 || 差值 < -(1L << 27) || 差值 > (1L << 27) - 4)
        throw new Exception("ELF 入口桩：AArch64 分支位移超出范围。");
    const uint 立即数 = cast(uint)((差值 >> 2) & 0x03FFFFFF);
    桩.写u32(0x94000000 | 立即数);
}

private ulong 解析目标(const ref 修正记录 修正, const ref 映像材料 材料,
    const ref 数据区布局 布局, ulong 数据虚拟地址, ulong 代码虚拟地址,
    ulong GOT基础虚拟地址, ulong PLT基础虚拟地址, bool 有导入)
{
    final switch (修正.目标)
    {
    case 目标种类.函数:
        if (修正.索引 >= 材料.函数表.length)
            throw new Exception("ELF 写出器：函数表索引越界。");
        return 代码虚拟地址 + 材料.函数表[cast(size_t)修正.索引].偏移;
    case 目标种类.文本:
        if (修正.索引 >= 布局.文本偏移.length)
            throw new Exception("ELF 写出器：文本表索引越界。");
        return 数据虚拟地址 + 布局.文本偏移[cast(size_t)修正.索引];
    case 目标种类.全局:
        if (修正.索引 >= 布局.全局偏移.length)
            throw new Exception("ELF 写出器：全局表索引越界。");
        return 数据虚拟地址 + 布局.全局偏移[cast(size_t)修正.索引];
    case 目标种类.外部导入:
        if (!有导入 || 修正.索引 >= 材料.导入表.length)
            throw new Exception("ELF 写出器：外部导入修正索引越界或无导入表。");
        return PLT基础虚拟地址 + 修正.索引 * 16;
    case 目标种类.导入槽:
        if (!有导入 || 修正.索引 >= 材料.导入表.length)
            throw new Exception("ELF 写出器：导入槽修正索引越界或无导入表。");
        return GOT基础虚拟地址 + 修正.索引 * 8;
    }
}
