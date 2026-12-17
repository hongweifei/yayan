module 后端.格式.ELF实现.动态表;

import 后端.接口.映像材料;
import 后端.格式.公共.字节缓冲;
import 后端.格式.公共.修正;

/// ELF 布局地址安全加法，溢出时报告统一格式错误。
ulong 安全加(ulong 甲, ulong 乙, string 上下文)
{
    if (甲 > ulong.max - 乙)
        throw new Exception("ELF 写出器：" ~ 上下文 ~ "溢出。");
    return 甲 + 乙;
}

/// 动态字符串表构造结果：库去重顺序、导入名/库名偏移及字符串表字节。
struct 动态字符串表
{
    string[] 库表;
    ulong[] 符号名偏移;
    ulong[] 库名偏移;
    ubyte[] 数据;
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

/// 按导入表顺序收集符号名与去重后的库名（空库名取 libc.so.6），构造以 NUL 开头的字符串表。
动态字符串表 构造动态字符串表(const ref 映像材料 材料)
{
    string[] 库表;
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
    ulong[] 符号名偏移;
    ulong[] 库名偏移;
    符号名偏移.length = 材料.导入表.length;
    foreach (i, 导入; 材料.导入表)
        符号名偏移[i] = 添加动态字符串(动态字符串, 字符串索引, 导入.名称);
    库名偏移.length = 库表.length;
    foreach (i, 库名; 库表)
        库名偏移[i] = 添加动态字符串(动态字符串, 字符串索引, 库名);

    动态字符串表 结果;
    结果.库表 = 库表;
    结果.符号名偏移 = 符号名偏移;
    结果.库名偏移 = 库名偏移;
    结果.数据 = 动态字符串.数据;
    return 结果;
}

/// 生成 Elf64_Sym 动态符号表：项 0 为空，其后为未定义全局函数符号。
ubyte[] 生成动态符号表(const(ulong)[] 符号名偏移)
{
    字节缓冲 动态符号表;
    动态符号表.写零(24);
    foreach (偏移; 符号名偏移)
    {
        动态符号表.写u32(cast(uint)偏移);
        动态符号表.写u8(0x12); // STB_GLOBAL | STT_FUNC
        动态符号表.写u8(0);
        动态符号表.写u16(0); // SHN_UNDEF
        动态符号表.写u64(0);
        动态符号表.写u64(0);
    }
    return 动态符号表.数据;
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

/// 生成 SysV DT_HASH 表，桶与链按标准 ELF 哈希覆盖每个导入符号。
ubyte[] 生成SysV哈希表(const ref 映像材料 材料, ulong 桶数, ulong 动态符号数)
{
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
    return 哈希表.数据;
}

/// 生成 GLOB_DAT 重定位表：每个导入对应一个 GOT 槽，按架构选择重定位类型。
ubyte[] 生成重定位表(const ref 映像材料 材料, ulong 槽基础虚拟地址, bool 是x86)
{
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
    return 重定位表.数据;
}

private void 写动态项(ref 字节缓冲 表, ulong 标签, ulong 值)
{
    表.写u64(标签);
    表.写u64(值);
}

/// 生成 .dynamic 表，所有地址均为最终虚拟地址，包含 DT_NEEDED 到 DT_DEBUG、DT_NULL。
ubyte[] 生成动态表(const(ulong)[] 库名偏移, ulong 哈希虚拟地址, ulong 字符串虚拟地址,
    ulong 符号虚拟地址, ulong 字符串大小, ulong 重定位虚拟地址, ulong 重定位大小)
{
    字节缓冲 动态表;
    foreach (偏移; 库名偏移)
        写动态项(动态表, 1, 偏移); // DT_NEEDED
    写动态项(动态表, 4, 哈希虚拟地址); // DT_HASH
    写动态项(动态表, 5, 字符串虚拟地址); // DT_STRTAB
    写动态项(动态表, 6, 符号虚拟地址); // DT_SYMTAB
    写动态项(动态表, 10, 字符串大小); // DT_STRSZ
    写动态项(动态表, 11, 24); // DT_SYMENT
    写动态项(动态表, 7, 重定位虚拟地址); // DT_RELA
    写动态项(动态表, 8, 重定位大小); // DT_RELASZ
    写动态项(动态表, 9, 24); // DT_RELAENT
    写动态项(动态表, 21, 0); // DT_DEBUG（RW 可写）
    写动态项(动态表, 0, 0); // DT_NULL
    return 动态表.数据;
}

/// 生成 RX 段末尾的 16 字节 PLT 桩：x86_64 经 RIP 相对跳至 GOT 槽，AArch64 经 ADRP/LDR/BR。
ubyte[] 生成PLT表(const ref 映像材料 材料, bool 是x86, ulong 基址, ulong PLT偏移,
    ulong 槽基础虚拟地址)
{
    ubyte[] PLT字节 = new ubyte[cast(size_t)(材料.导入表.length * 16)];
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
    return PLT字节;
}
