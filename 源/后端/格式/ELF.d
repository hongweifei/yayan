module 后端.格式.ELF;

import 后端.映像.映像材料;
import 后端.格式.二进制;

/// 写出 ELF64 可执行文件。
///
/// 布局：ELF 头与程序头位于文件起始；可执行 PT_LOAD 从偏移 0 映射装载基址，
/// 依次包含入口桩与代码；可写 PT_LOAD 页对齐在后，包含数据区并使 memsz 覆盖保留内存。
/// Linux 入口桩从内核入口栈取 argc/argv/envp 后调用映像入口并退出；
/// 裸机入口桩先把栈指针设为 装载基址 + 栈顶偏移，再调用映像入口。
ubyte[] 写出ELF(ref const 映像材料 材料)
{
    if (材料.格式 != 格式类型.ELF64)
        throw new Exception("ELF 写出器：映像材料格式不是 ELF64。");
    if (材料.系统 != 系统类型.linux && 材料.系统 != 系统类型.baremetal)
        throw new Exception("ELF 写出器：仅支持 Linux 与裸机。");
    if (材料.入口偏移 >= 材料.代码.length)
        throw new Exception("ELF 写出器：入口偏移超出代码范围。");

    enum ulong 页大小 = 0x1000;
    enum ulong 程序头数量 = 3;
    const 基址 = 材料.装载基址;
    const 机器 = 材料.架构 == 架构类型.x86_64 ? ushort(62) : ushort(183);

    const 桩偏移 = 对齐向上(64 + 程序头数量 * 56, 16);
    const 桩长度 = 入口桩长度(材料);
    const 代码偏移 = 对齐向上(桩偏移 + 桩长度, 16);
    const 可执行结束 = 代码偏移 + 材料.代码.length;
    const 数据偏移 = 对齐向上(可执行结束, 页大小);
    const 数据虚拟地址 = 基址 + 数据偏移;
    const 代码虚拟地址 = 基址 + 代码偏移;
    const 入口虚拟地址 = 代码虚拟地址 + 材料.入口偏移;

    auto 布局 = 构造数据区(材料);
    ubyte[] 数据字节 = 布局.字节.dup;
    const 数据文件大小 = 数据字节.length;
    const 数据内存大小 = 数据文件大小 + 材料.保留内存;

    ulong 栈顶偏移 = 材料.栈顶偏移;
    if (栈顶偏移 == 0)
        栈顶偏移 = 数据偏移 + 数据内存大小;
    const 栈顶地址 = 基址 + 栈顶偏移;

    const 桩字节 = 生成入口桩(材料, 基址, 桩偏移, 入口虚拟地址, 栈顶地址);
    if (桩字节.length != 桩长度)
        throw new Exception("ELF 写出器：入口桩长度不一致。");

    ubyte[] 代码字节 = 材料.代码.dup;
    foreach (ref 修正; 材料.修正表)
    {
        检查修正组合(修正);
        const 字段长 = 修正字段大小(修正.类型);
        if (修正.区域 == 所在区域.代码)
        {
            检查范围(代码字节, 修正.偏移, 字段长, "ELF 代码修正");
            const 目标 = 解析目标(修正, 材料, 布局, 数据虚拟地址, 代码虚拟地址);
            回填修正字段(代码字节, 修正.偏移, 修正.类型,
                代码虚拟地址 + 修正.偏移, 目标 + cast(ulong)修正.加数, "ELF 代码修正");
        }
        else
        {
            检查范围(数据字节, 修正.偏移, 字段长, "ELF 数据修正");
            const 目标 = 解析目标(修正, 材料, 布局, 数据虚拟地址, 代码虚拟地址);
            回填修正字段(数据字节, 修正.偏移, 修正.类型,
                数据虚拟地址 + 修正.偏移, 目标 + cast(ulong)修正.加数, "ELF 数据修正");
        }
    }

    字节缓冲 文件;
    // ELF64 头。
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
    文件.写u64(基址 + 桩偏移); // e_entry 指向入口桩
    文件.写u64(64); // e_phoff
    文件.写u64(0); // e_shoff
    文件.写u32(0); // e_flags
    文件.写u16(64); // e_ehsize
    文件.写u16(56); // e_phentsize
    文件.写u16(cast(ushort)程序头数量);
    文件.写u16(64); // e_shentsize
    文件.写u16(0); // e_shnum
    文件.写u16(0); // e_shstrndx

    写程序头(文件, 1, 5, 0, 基址, 基址, 可执行结束, 可执行结束, 页大小);
    写程序头(文件, 1, 6, 数据偏移, 数据虚拟地址, 数据虚拟地址,
        数据文件大小, 数据内存大小, 页大小);
    写程序头(文件, 0x6474E551, 6, 0, 0, 0, 0, 0, 16); // PT_GNU_STACK 不可执行

    文件.补零到(桩偏移);
    文件.追加(桩字节);
    文件.补零到(代码偏移);
    文件.追加(代码字节);
    文件.补零到(数据偏移);
    文件.追加(数据字节);
    return 文件.数据;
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
        return 是裸机(材料) ? 17 : 32;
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
        // from Linux x86_64 内核入口：rsp -> argc, argv, envp。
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
    if (下条指令地址 > cast(ulong)long.max || 目标地址 > cast(ulong)long.max)
        throw new Exception("ELF 入口桩：调用地址超出范围。");
    const long 差值 = cast(long)目标地址 - cast(long)下条指令地址;
    if (差值 < cast(long)int.min || 差值 > cast(long)int.max)
        throw new Exception("ELF 入口桩：相对调用位移超出范围。");
    桩.写u32(cast(uint)cast(int)差值);
}

private void 写入分支(ref 字节缓冲 桩, ulong 指令地址, ulong 目标地址)
{
    if (指令地址 > cast(ulong)long.max || 目标地址 > cast(ulong)long.max)
        throw new Exception("ELF 入口桩：分支地址超出范围。");
    const long 差值 = cast(long)目标地址 - cast(long)指令地址;
    if ((差值 & 3) != 0 || 差值 < -(1L << 27) || 差值 > (1L << 27) - 4)
        throw new Exception("ELF 入口桩：AArch64 分支位移超出范围。");
    const uint 立即数 = cast(uint)((差值 >> 2) & 0x03FFFFFF);
    桩.写u32(0x94000000 | 立即数);
}

private ulong 解析目标(const ref 修正记录 修正, const ref 映像材料 材料,
    const ref 数据区布局 布局, ulong 数据虚拟地址, ulong 代码虚拟地址)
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
    case 目标种类.导入槽:
        throw new Exception("ELF 写出器：当前不支持外部导入修正。");
    }
}
