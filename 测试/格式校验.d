module 格式校验;

import std.digest.sha : SHA256;
import std.format : format;

/// ELF 机器类型。
enum ELF机器类型 : ushort
{
    x86_64 = 62,
    aarch64 = 183,
}

/// ELF 程序头类型。
enum ELF程序头类型 : uint
{
    PT_NULL = 0,
    PT_LOAD = 1,
    PT_DYNAMIC = 2,
    PT_INTERP = 3,
    PT_PHDR = 6,
    PT_GNU_STACK = 0x6474e551,
}

/// ELF 程序头权限位。
enum ELF权限 : uint
{
    可执行 = 1,
    可写 = 2,
    可读 = 4,
}

/// PE COFF 机器类型。
enum PE机器类型 : ushort
{
    x86_64 = 0x8664,
    arm64 = 0xAA64,
}

/// Mach-O 常量。
enum MachO常量 : uint
{
    魔数64 = 0xFEEDFACF,
    CPU_X86_64 = 0x01000007,
    CPU_ARM64 = 0x0100000C,
    文件类型可执行 = 2,
    LC_SEGMENT_64 = 0x19,
    LC_UNIXTHREAD = 0x5,
    LC_CODE_SIGNATURE = 0x1D,
    LC_MAIN = 0x80000028,
    SuperBlob魔数 = 0xFADE0CC0,
    CodeDirectory魔数 = 0xFADE0C02,
}

/// 带严格边界检查的小端与大端字节读取器。
private class 字节读取器
{
    const(ubyte)[] 字节;
    string[] 问题;

    this(const(ubyte)[] 输入)
    {
        字节 = 输入;
    }

    bool 在范围内(ulong 偏移, ulong 长度) const
    {
        if (偏移 > cast(ulong)字节.length)
            return false;
        return 长度 <= cast(ulong)字节.length - 偏移;
    }

    bool 取切片(ulong 偏移, ulong 长度, string 字段, out const(ubyte)[] 切片)
    {
        切片 = null;
        if (!在范围内(偏移, 长度))
        {
            问题 ~= format("%s 越界：偏移 %s，长度 %s，文件大小 %s。",
                字段, 偏移, 长度, 字节.length);
            return false;
        }
        切片 = 字节[cast(size_t)偏移 .. cast(size_t)(偏移 + 长度)];
        return true;
    }

    bool 读u8(ulong 偏移, string 字段, out ubyte 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 1, 字段, 切片))
            return false;
        值 = 切片[0];
        return true;
    }

    bool 读u16(ulong 偏移, string 字段, out ushort 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 2, 字段, 切片))
            return false;
        值 = cast(ushort)(cast(ushort)切片[0] | (cast(ushort)切片[1] << 8));
        return true;
    }

    bool 读u32(ulong 偏移, string 字段, out uint 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 4, 字段, 切片))
            return false;
        值 = cast(uint)切片[0] |
            (cast(uint)切片[1] << 8) |
            (cast(uint)切片[2] << 16) |
            (cast(uint)切片[3] << 24);
        return true;
    }

    bool 读u64(ulong 偏移, string 字段, out ulong 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 8, 字段, 切片))
            return false;
        foreach (i; 0 .. 8)
            值 |= cast(ulong)切片[i] << (8 * i);
        return true;
    }

    bool 读大端u32(ulong 偏移, string 字段, out uint 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 4, 字段, 切片))
            return false;
        值 = (cast(uint)切片[0] << 24) |
            (cast(uint)切片[1] << 16) |
            (cast(uint)切片[2] << 8) |
            cast(uint)切片[3];
        return true;
    }

    bool 读大端u64(ulong 偏移, string 字段, out ulong 值)
    {
        值 = 0;
        const(ubyte)[] 切片;
        if (!取切片(偏移, 8, 字段, 切片))
            return false;
        foreach (i; 0 .. 8)
            值 |= cast(ulong)切片[i] << (8 * (7 - i));
        return true;
    }

    /// 读取固定长度的零填充名称字段。
    bool 读名称(ulong 偏移, size_t 长度, string 字段, out string 名称)
    {
        名称 = "";
        const(ubyte)[] 切片;
        if (!取切片(偏移, 长度, 字段, 切片))
            return false;
        size_t 有效 = 0;
        while (有效 < 切片.length && 切片[有效] != 0)
            有效++;
        名称 = cast(string)(切片[0 .. 有效].idup);
        return true;
    }

    /// 读取零结尾字符串；最大长度为零表示读到文件末尾。
    bool 读零结尾(ulong 偏移, ulong 最大长, string 字段, out string 文本)
    {
        文本 = "";
        if (偏移 > cast(ulong)字节.length)
        {
            问题 ~= format("%s 越界：偏移 %s，文件大小 %s。",
                字段, 偏移, 字节.length);
            return false;
        }
        ulong 可读 = cast(ulong)字节.length - 偏移;
        ulong 上限 = 最大长 == 0 || 最大长 > 可读 ? 可读 : 最大长;
        ulong 结束 = 0;
        while (结束 < 上限 && 字节[cast(size_t)(偏移 + 结束)] != 0)
            结束++;
        if (结束 >= 上限)
        {
            问题 ~= format("%s 未在边界内找到零结束字节：偏移 %s，最大长度 %s。",
                字段, 偏移, 上限);
            return false;
        }
        const(ubyte)[] 切片 = 字节[cast(size_t)偏移 .. cast(size_t)(偏移 + 结束)];
        文本 = cast(string)切片.idup;
        return true;
    }
}

/// ELF64 程序头条目。
struct ELF程序头
{
    uint 类型;
    uint 权限;
    ulong 文件偏移;
    ulong 虚拟地址;
    ulong 物理地址;
    ulong 文件大小;
    ulong 内存大小;
    ulong 对齐;
}

/// ELF64 节段头条目。
struct ELF节段头
{
    string 名称;
    uint 名称偏移;
    uint 类型;
    ulong 标志;
    ulong 虚拟地址;
    ulong 文件偏移;
    ulong 大小;
    uint 链接;
    uint 信息;
    ulong 对齐;
    ulong 项大小;
}

/// ELF64 解析与校验结果。
struct ELF检查结果
{
    ushort 文件类型;
    ushort 机器类型;
    uint 版本;
    ulong 入口地址;
    ulong 程序头偏移;
    ushort 程序头项大小;
    ushort 程序头数量;
    ELF程序头[] 程序头表;
    ulong 节段头偏移;
    ushort 节段头项大小;
    ushort 节段头数量;
    ushort 节段名表下标;
    ELF节段头[] 节段表;
    bool 存在PT_INTERP;
    bool 存在PT_DYNAMIC;
    bool 存在PT_PHDR;
    bool 存在PT_GNU_STACK;
    bool 栈可执行;
    bool 是动态;
    string 动态链接器;
    string[] 动态库;
    string[] 动态导入符号;
    ulong[] GLOB_DAT目标地址;
    ulong 重定位类型;
    ulong 重定位数量;
    ulong 哈希桶数;
    ulong 哈希链数;
    bool 有DT_DEBUG;
    ulong 动态段偏移;
    ulong 动态段大小;
    string[] 问题集;

    bool 通过() const
    {
        return 问题集.length == 0;
    }
}

/// 解析并校验 ELF64 可执行文件。格式非法时在结果的问题集记录具体原因。
ELF检查结果 校验ELF(const(ubyte)[] 字节)
{
    auto 结果 = ELF检查结果.init;
    auto r = new 字节读取器(字节);

    ELF检查结果 结束()
    {
        结果.问题集 = r.问题;
        return 结果;
    }

    if (字节.length < 64)
    {
        r.问题 ~= format("ELF 头截断：需要 64 字节，实际 %s 字节。", 字节.length);
        return 结束();
    }

    const(ubyte)[] 头切片;
    if (!r.取切片(0, 64, "ELF 头", 头切片))
        return 结束();

    if (头切片[0] != 0x7f || 头切片[1] != 'E' ||
        头切片[2] != 'L' || 头切片[3] != 'F')
    {
        r.问题 ~= "ELF 魔数错误：应为 7f 45 4c 46。";
        return 结束();
    }
    if (头切片[4] != 2)
    {
        r.问题 ~= format("ELF 不是 64 位文件：EI_CLASS=%s，应为 2。", 头切片[4]);
        return 结束();
    }
    if (头切片[5] != 1)
    {
        r.问题 ~= format("ELF 不是小端序：EI_DATA=%s，应为 1。", 头切片[5]);
        return 结束();
    }
    if (头切片[6] != 1)
        r.问题 ~= format("ELF 标识版本不是 1：EI_VERSION=%s。", 头切片[6]);

    if (!r.读u16(16, "ELF e_type", 结果.文件类型) ||
        !r.读u16(18, "ELF e_machine", 结果.机器类型) ||
        !r.读u32(20, "ELF e_version", 结果.版本) ||
        !r.读u64(24, "ELF e_entry", 结果.入口地址) ||
        !r.读u64(32, "ELF e_phoff", 结果.程序头偏移) ||
        !r.读u64(40, "ELF e_shoff", 结果.节段头偏移) ||
        !r.读u16(52, "ELF e_ehsize", 结果.程序头项大小) ||
        !r.读u16(54, "ELF e_phentsize", 结果.程序头项大小) ||
        !r.读u16(56, "ELF e_phnum", 结果.程序头数量) ||
        !r.读u16(58, "ELF e_shentsize", 结果.节段头项大小) ||
        !r.读u16(60, "ELF e_shnum", 结果.节段头数量) ||
        !r.读u16(62, "ELF e_shstrndx", 结果.节段名表下标))
        return 结束();

    // e_ehsize 与 e_phentsize 分别读取，避免复用错误字段。
    {
        ushort 头大小;
        if (!r.读u16(52, "ELF e_ehsize", 头大小))
            return 结束();
        if (头大小 != 64)
            r.问题 ~= format("ELF 头大小 %s 不是 64。", 头大小);
    }

    if (结果.文件类型 != 2)
        r.问题 ~= format("ELF 文件类型 %s 不是 ET_EXEC(2)。", 结果.文件类型);
    if (结果.机器类型 != ELF机器类型.x86_64 &&
        结果.机器类型 != ELF机器类型.aarch64)
        r.问题 ~= format("不支持的 ELF 机器类型 %s（需要 62 或 183）。",
            结果.机器类型);
    if (结果.版本 != 1)
        r.问题 ~= format("ELF 版本 %s 不是 1。", 结果.版本);
    if (结果.程序头项大小 != 56)
        r.问题 ~= format("ELF 程序头项大小 %s 不是 56。", 结果.程序头项大小);
    if (结果.程序头数量 == 0)
        r.问题 ~= "ELF 缺少程序头表。";

    if (结果.程序头数量 > 0 && 结果.程序头项大小 == 56)
    {
        ulong 表大小 = cast(ulong)结果.程序头数量 * 56;
        if (!r.在范围内(结果.程序头偏移, 表大小))
        {
            r.问题 ~= format("ELF 程序头表越界：偏移 %s，数量 %s。",
                结果.程序头偏移, 结果.程序头数量);
        }
        else
        {
            foreach (i; 0 .. 结果.程序头数量)
            {
                ulong 基 = 结果.程序头偏移 + cast(ulong)i * 56;
                ELF程序头 p;
                if (!r.读u32(基 + 0, "ELF p_type", p.类型) ||
                    !r.读u32(基 + 4, "ELF p_flags", p.权限) ||
                    !r.读u64(基 + 8, "ELF p_offset", p.文件偏移) ||
                    !r.读u64(基 + 16, "ELF p_vaddr", p.虚拟地址) ||
                    !r.读u64(基 + 24, "ELF p_paddr", p.物理地址) ||
                    !r.读u64(基 + 32, "ELF p_filesz", p.文件大小) ||
                    !r.读u64(基 + 40, "ELF p_memsz", p.内存大小) ||
                    !r.读u64(基 + 48, "ELF p_align", p.对齐))
                    break;
                结果.程序头表 ~= p;
                if (p.类型 == ELF程序头类型.PT_INTERP)
                    结果.存在PT_INTERP = true;
                else if (p.类型 == ELF程序头类型.PT_DYNAMIC)
                    结果.存在PT_DYNAMIC = true;
                else if (p.类型 == ELF程序头类型.PT_PHDR)
                    结果.存在PT_PHDR = true;
                else if (p.类型 == ELF程序头类型.PT_GNU_STACK)
                {
                    结果.存在PT_GNU_STACK = true;
                    结果.栈可执行 = (p.权限 & ELF权限.可执行) != 0;
                }
                if (p.类型 == ELF程序头类型.PT_LOAD)
                {
                    if (!r.在范围内(p.文件偏移, p.文件大小))
                        r.问题 ~= format("ELF PT_LOAD[%s] 文件范围越界：偏移 %s，大小 %s。",
                            i, p.文件偏移, p.文件大小);
                    if (p.内存大小 < p.文件大小)
                        r.问题 ~= format("ELF PT_LOAD[%s] 内存大小 %s 小于文件大小 %s。",
                            i, p.内存大小, p.文件大小);
                    if (p.对齐 > 1 && (p.文件偏移 % p.对齐) != (p.虚拟地址 % p.对齐))
                        r.问题 ~= format("ELF PT_LOAD[%s] 文件偏移 %s 与虚拟地址 0x%x 未按对齐 %s 同余。",
                            i, p.文件偏移, p.虚拟地址, p.对齐);
                    if (p.内存大小 > ulong.max - p.虚拟地址)
                        r.问题 ~= format("ELF PT_LOAD[%s] 虚拟地址范围溢出：0x%x + 0x%x。",
                            i, p.虚拟地址, p.内存大小);
                }
                else if (p.文件大小 > 0 && !r.在范围内(p.文件偏移, p.文件大小))
                    r.问题 ~= format("ELF 程序头[%s] 文件范围越界：类型 0x%x，偏移 %s，大小 %s。",
                        i, p.类型, p.文件偏移, p.文件大小);
            }

            bool 找到入口段 = false;
            bool 入口可执行 = false;
            foreach (p; 结果.程序头表)
            {
                if (p.类型 != ELF程序头类型.PT_LOAD)
                    continue;
                if (p.内存大小 > ulong.max - p.虚拟地址)
                {
                    r.问题 ~= format("ELF PT_LOAD 虚拟地址范围溢出：0x%x + 0x%x。",
                        p.虚拟地址, p.内存大小);
                    continue;
                }
                if (结果.入口地址 >= p.虚拟地址 &&
                    结果.入口地址 < p.虚拟地址 + p.内存大小)
                {
                    找到入口段 = true;
                    入口可执行 = (p.权限 & ELF权限.可执行) != 0;
                    break;
                }
            }
            if (结果.入口地址 == 0)
                r.问题 ~= "ELF 入口地址为零。";
            else if (!找到入口段)
                r.问题 ~= format("ELF 入口地址 0x%x 不在任何 PT_LOAD 段内。", 结果.入口地址);
            else if (!入口可执行)
                r.问题 ~= format("ELF 入口地址 0x%x 所在 PT_LOAD 段不可执行。", 结果.入口地址);
        }
    }

    校验ELF加载段(结果, 字节, r.问题);
    校验ELF动态(字节, r, 结果);

    if (!(结果.节段头偏移 == 0 && 结果.节段头数量 == 0))
    {
        if (结果.节段头项大小 != 64)
            r.问题 ~= format("ELF 节段头项大小 %s 不是 64。", 结果.节段头项大小);
        if (结果.节段头数量 == 0)
            r.问题 ~= "ELF 节段头偏移非零但节段数量为零。";
        if (结果.节段头项大小 == 64 && 结果.节段头数量 > 0)
        {
            ulong 表大小 = cast(ulong)结果.节段头数量 * 64;
            if (!r.在范围内(结果.节段头偏移, 表大小))
            {
                r.问题 ~= format("ELF 节段头表越界：偏移 %s，数量 %s。",
                    结果.节段头偏移, 结果.节段头数量);
            }
            else
            {
                foreach (i; 0 .. 结果.节段头数量)
                {
                    ulong 基 = 结果.节段头偏移 + cast(ulong)i * 64;
                    ELF节段头 s;
                    if (!r.读u32(基 + 0, "ELF sh_name", s.名称偏移) ||
                        !r.读u32(基 + 4, "ELF sh_type", s.类型) ||
                        !r.读u64(基 + 8, "ELF sh_flags", s.标志) ||
                        !r.读u64(基 + 16, "ELF sh_addr", s.虚拟地址) ||
                        !r.读u64(基 + 24, "ELF sh_offset", s.文件偏移) ||
                        !r.读u64(基 + 32, "ELF sh_size", s.大小) ||
                        !r.读u32(基 + 40, "ELF sh_link", s.链接) ||
                        !r.读u32(基 + 44, "ELF sh_info", s.信息) ||
                        !r.读u64(基 + 48, "ELF sh_addralign", s.对齐) ||
                        !r.读u64(基 + 56, "ELF sh_entsize", s.项大小))
                        break;
                    if (s.类型 != 8 && s.大小 > 0 && !r.在范围内(s.文件偏移, s.大小))
                        r.问题 ~= format("ELF 节段[%s] 文件范围越界：偏移 %s，大小 %s。",
                            i, s.文件偏移, s.大小);
                    结果.节段表 ~= s;
                }

                if (结果.节段名表下标 != 0)
                {
                    if (结果.节段名表下标 >= 结果.节段表.length)
                        r.问题 ~= format("ELF 节段名称表下标 %s 越界（节段数 %s）。",
                            结果.节段名表下标, 结果.节段表.length);
                    else
                    {
                        auto 名表 = 结果.节段表[结果.节段名表下标];
                        if (r.在范围内(名表.文件偏移, 名表.大小))
                        {
                            foreach (ref s; 结果.节段表)
                            {
                                if (s.名称偏移 >= 名表.大小)
                                    continue;
                                string 名称;
                                if (r.读零结尾(名表.文件偏移 + s.名称偏移,
                                        名表.大小 - s.名称偏移, "ELF 节段名称", 名称))
                                    s.名称 = 名称;
                            }
                        }
                        else
                            r.问题 ~= "ELF 节段名称字符串表文件范围越界。";
                    }
                }
            }
        }
    }

    return 结束();
}

private ulong ELF名称哈希(string 名)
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

private bool 映射ELF范围(const ref ELF检查结果 结果, const(ubyte)[] 字节,
    ulong 虚拟地址, ulong 长度, bool 要求可写, string 用途,
    out ulong 文件偏移, ref string[] 问题)
{
    文件偏移 = 0;
    if (虚拟地址 > ulong.max - 长度)
    {
        问题 ~= format("%s 虚拟地址范围溢出：0x%x + %s。", 用途, 虚拟地址, 长度);
        return false;
    }
    foreach (p; 结果.程序头表)
    {
        if (p.类型 != ELF程序头类型.PT_LOAD)
            continue;
        if (要求可写 && (p.权限 & ELF权限.可写) == 0)
            continue;
        if (p.文件大小 > ulong.max - p.虚拟地址)
            continue;
        const ulong 文件映射末端 = p.虚拟地址 + p.文件大小;
        if (虚拟地址 < p.虚拟地址 || 虚拟地址 > 文件映射末端)
            continue;
        if (长度 > 文件映射末端 - 虚拟地址)
            continue;
        const ulong 差值 = 虚拟地址 - p.虚拟地址;
        if (差值 > ulong.max - p.文件偏移)
            continue;
        const ulong 文件位置 = p.文件偏移 + 差值;
        if (文件位置 > 字节.length || 长度 > 字节.length - 文件位置)
        {
            问题 ~= format("%s 虚拟地址 0x%x 对应文件范围越界。", 用途, 虚拟地址);
            return false;
        }
        文件偏移 = 文件位置;
        return true;
    }
    问题 ~= format("%s 虚拟地址 0x%x（长度 %s）不在%s PT_LOAD 文件映射内。",
        用途, 虚拟地址, 长度, 要求可写 ? "可写" : "任何");
    return false;
}

private void 校验ELF加载段(const ref ELF检查结果 结果, const(ubyte)[] 字节,
    ref string[] 问题)
{
    foreach (i; 0 .. 结果.程序头表.length)
    {
        const p = 结果.程序头表[i];
        if (p.类型 != ELF程序头类型.PT_LOAD)
            continue;
        if (p.虚拟地址 > ulong.max - p.内存大小 ||
            p.文件偏移 > ulong.max - p.文件大小)
            continue;
        foreach (j; i + 1 .. 结果.程序头表.length)
        {
            const q = 结果.程序头表[j];
            if (q.类型 != ELF程序头类型.PT_LOAD)
                continue;
            if (q.虚拟地址 > ulong.max - q.内存大小 ||
                q.文件偏移 > ulong.max - q.文件大小)
                continue;
            if (p.文件大小 > 0 && q.文件大小 > 0 &&
                p.文件偏移 < q.文件偏移 + q.文件大小 &&
                q.文件偏移 < p.文件偏移 + p.文件大小)
                问题 ~= format("ELF PT_LOAD[%s] 与 PT_LOAD[%s] 文件范围重叠。", i, j);
            if (p.内存大小 > 0 && q.内存大小 > 0 &&
                p.虚拟地址 < q.虚拟地址 + q.内存大小 &&
                q.虚拟地址 < p.虚拟地址 + p.内存大小)
                问题 ~= format("ELF PT_LOAD[%s] 与 PT_LOAD[%s] 虚拟地址范围重叠。", i, j);
        }
    }
}

private void 校验ELF动态(const(ubyte)[] 字节, 字节读取器 r, ref ELF检查结果 结果)
{
    if (!结果.存在PT_INTERP && !结果.存在PT_DYNAMIC)
        return;
    结果.是动态 = true;
    if (!结果.存在PT_INTERP)
        r.问题 ~= "动态 ELF 缺少 PT_INTERP。";
    if (!结果.存在PT_DYNAMIC)
        r.问题 ~= "动态 ELF 缺少 PT_DYNAMIC。";
    if (!结果.存在PT_PHDR)
        r.问题 ~= "动态 ELF 缺少 PT_PHDR。";

    // PT_PHDR 必须覆盖程序头表并映射到文件。
    foreach (p; 结果.程序头表)
    {
        if (p.类型 != ELF程序头类型.PT_PHDR)
            continue;
        const ulong 表大小 = cast(ulong)结果.程序头数量 * 56;
        bool 覆盖 = false;
        if (p.文件偏移 <= 结果.程序头偏移 &&
            p.文件偏移 <= ulong.max - p.文件大小 &&
            结果.程序头偏移 <= ulong.max - 表大小)
        {
            const ulong 段末端 = p.文件偏移 + p.文件大小;
            const ulong 头表末端 = 结果.程序头偏移 + 表大小;
            if (头表末端 <= 段末端)
                覆盖 = true;
        }
        if (!覆盖)
            r.问题 ~= "动态 ELF 的 PT_PHDR 未覆盖程序头表。";
        ulong 映射偏移;
        if (映射ELF范围(结果, 字节, p.虚拟地址, p.文件大小, false,
                "ELF PT_PHDR", 映射偏移, r.问题) && 映射偏移 != p.文件偏移)
            r.问题 ~= "动态 ELF 的 PT_PHDR 虚拟地址未映射到自身文件偏移。";
    }

    // PT_INTERP 必须位于文件范围内并以 NUL 终止。
    bool 已见解释器 = false;
    ELF程序头 解释器头;
    foreach (p; 结果.程序头表)
    {
        if (p.类型 != ELF程序头类型.PT_INTERP)
            continue;
        if (已见解释器)
        {
            r.问题 ~= "ELF 存在多个 PT_INTERP。";
            continue;
        }
        已见解释器 = true;
        解释器头 = p;
    }
    if (已见解释器)
    {
        if (解释器头.文件大小 == 0 ||
            !r.在范围内(解释器头.文件偏移, 解释器头.文件大小))
            r.问题 ~= "ELF PT_INTERP 文件范围无效。";
        else
        {
            if (字节[cast(size_t)(解释器头.文件偏移 + 解释器头.文件大小 - 1)] != 0)
                r.问题 ~= "ELF PT_INTERP 字符串未以 NUL 终止。";
            string 文本;
            if (r.读零结尾(解释器头.文件偏移, 解释器头.文件大小,
                    "ELF PT_INTERP", 文本))
            {
                if (文本.length == 0)
                    r.问题 ~= "ELF PT_INTERP 字符串为空。";
                结果.动态链接器 = 文本;
            }
            ulong 映射偏移;
            if (映射ELF范围(结果, 字节, 解释器头.虚拟地址, 解释器头.文件大小,
                    false, "ELF PT_INTERP", 映射偏移, r.问题) &&
                映射偏移 != 解释器头.文件偏移)
                r.问题 ~= "ELF PT_INTERP 虚拟地址未映射到自身文件偏移。";
        }
    }

    // 查找并解析 PT_DYNAMIC。
    bool 已见动态 = false;
    ELF程序头 动态头;
    foreach (p; 结果.程序头表)
    {
        if (p.类型 != ELF程序头类型.PT_DYNAMIC)
            continue;
        if (已见动态)
        {
            r.问题 ~= "ELF 存在多个 PT_DYNAMIC。";
            continue;
        }
        已见动态 = true;
        动态头 = p;
    }
    if (!已见动态)
        return;
    结果.动态段偏移 = 动态头.文件偏移;
    结果.动态段大小 = 动态头.文件大小;
    if (动态头.文件大小 < 16 || 动态头.文件大小 % 16 != 0)
        r.问题 ~= format("ELF PT_DYNAMIC 大小 %s 不是 16 的正整数倍。",
            动态头.文件大小);
    if (!r.在范围内(动态头.文件偏移, 动态头.文件大小))
    {
        r.问题 ~= "ELF PT_DYNAMIC 文件范围越界。";
        return;
    }
    ulong 映射动态偏移;
    if (映射ELF范围(结果, 字节, 动态头.虚拟地址, 动态头.文件大小,
            false, "ELF PT_DYNAMIC", 映射动态偏移, r.问题) &&
        映射动态偏移 != 动态头.文件偏移)
        r.问题 ~= "ELF PT_DYNAMIC 虚拟地址未映射到自身文件偏移。";

    const ulong 动态项数 = 动态头.文件大小 / 16;
    ulong[] 需求偏移;
    bool 有哈希 = false;
    bool 有字符串表 = false;
    bool 有符号表 = false;
    bool 有字符串大小 = false;
    bool 有符号项大小 = false;
    bool 有重定位表 = false;
    bool 有重定位大小 = false;
    bool 有重定位项大小 = false;
    bool 有调试 = false;
    ulong 哈希地址, 字符串表地址, 符号表地址, 字符串表大小, 符号项大小;
    ulong 重定位地址, 重定位表大小, 重定位项大小, 调试值;
    bool 遇到空项 = false;

    foreach (i; 0 .. 动态项数)
    {
        ulong 标签, 值;
        const ulong 基 = 动态头.文件偏移 + i * 16;
        if (!r.读u64(基, "ELF 动态标签", 标签) ||
            !r.读u64(基 + 8, "ELF 动态值", 值))
            break;
        if (标签 == 0)
        {
            遇到空项 = true;
            break;
        }
        switch (标签)
        {
        case 1: // DT_NEEDED
            需求偏移 ~= 值;
            break;
        case 4: // DT_HASH
            有哈希 = true;
            哈希地址 = 值;
            break;
        case 5: // DT_STRTAB
            有字符串表 = true;
            字符串表地址 = 值;
            break;
        case 6: // DT_SYMTAB
            有符号表 = true;
            符号表地址 = 值;
            break;
        case 7: // DT_RELA
            有重定位表 = true;
            重定位地址 = 值;
            break;
        case 8: // DT_RELASZ
            有重定位大小 = true;
            重定位表大小 = 值;
            break;
        case 9: // DT_RELAENT
            有重定位项大小 = true;
            重定位项大小 = 值;
            break;
        case 10: // DT_STRSZ
            有字符串大小 = true;
            字符串表大小 = 值;
            break;
        case 11: // DT_SYMENT
            有符号项大小 = true;
            符号项大小 = 值;
            break;
        case 21: // DT_DEBUG
            有调试 = true;
            调试值 = 值;
            break;
        default:
            break;
        }
    }
    if (!遇到空项)
        r.问题 ~= "ELF PT_DYNAMIC 缺少 DT_NULL 终止项。";
    if (需求偏移.length == 0)
        r.问题 ~= "动态 ELF 缺少 DT_NEEDED。";

    bool 表信息完整 = true;
    if (!有哈希) { r.问题 ~= "动态 ELF 缺少 DT_HASH。"; 表信息完整 = false; }
    if (!有字符串表) { r.问题 ~= "动态 ELF 缺少 DT_STRTAB。"; 表信息完整 = false; }
    if (!有符号表) { r.问题 ~= "动态 ELF 缺少 DT_SYMTAB。"; 表信息完整 = false; }
    if (!有字符串大小) { r.问题 ~= "动态 ELF 缺少 DT_STRSZ。"; 表信息完整 = false; }
    if (!有符号项大小) { r.问题 ~= "动态 ELF 缺少 DT_SYMENT。"; 表信息完整 = false; }
    if (!有重定位表) { r.问题 ~= "动态 ELF 缺少 DT_RELA。"; 表信息完整 = false; }
    if (!有重定位大小) { r.问题 ~= "动态 ELF 缺少 DT_RELASZ。"; 表信息完整 = false; }
    if (!有重定位项大小) { r.问题 ~= "动态 ELF 缺少 DT_RELAENT。"; 表信息完整 = false; }
    if (!有调试) { r.问题 ~= "动态 ELF 缺少 DT_DEBUG。"; 表信息完整 = false; }
    else if (调试值 != 0)
        r.问题 ~= format("动态 ELF 的 DT_DEBUG 值 %s 不是零。", 调试值);
    if (!表信息完整)
        return;
    结果.有DT_DEBUG = 有调试;

    // 动态字符串表。
    if (字符串表大小 == 0)
        r.问题 ~= "ELF 动态字符串表大小为零。";
    ulong 字符串文件偏移;
    if (!映射ELF范围(结果, 字节, 字符串表地址, 字符串表大小, false,
            "ELF 动态字符串表", 字符串文件偏移, r.问题))
        return;
    if (字符串表大小 > 0 && 字节[cast(size_t)字符串文件偏移] != 0)
        r.问题 ~= "ELF 动态字符串表未以 NUL 开头。";
    foreach (i, 偏移; 需求偏移)
    {
        if (偏移 >= 字符串表大小)
        {
            r.问题 ~= format("ELF DT_NEEDED[%s] 字符串偏移 %s 超过字符串表大小 %s。",
                i, 偏移, 字符串表大小);
            continue;
        }
        string 文本;
        if (r.读零结尾(字符串文件偏移 + 偏移, 字符串表大小 - 偏移,
                "ELF DT_NEEDED 字符串", 文本))
        {
            if (文本.length == 0)
                r.问题 ~= format("ELF DT_NEEDED[%s] 库名为空。", i);
            结果.动态库 ~= 文本;
        }
    }

    if (符号项大小 != 24)
    {
        r.问题 ~= format("ELF DT_SYMENT %s 不是 24。", 符号项大小);
        return;
    }
    if (重定位项大小 != 24)
    {
        r.问题 ~= format("ELF DT_RELAENT %s 不是 24。", 重定位项大小);
        return;
    }

    // SysV 哈希表。
    ulong 哈希文件偏移;
    if (!映射ELF范围(结果, 字节, 哈希地址, 8, false, "ELF 哈希表头",
            哈希文件偏移, r.问题))
        return;
    uint 桶数, 链数;
    if (!r.读u32(哈希文件偏移, "ELF 哈希表 nbucket", 桶数) ||
        !r.读u32(哈希文件偏移 + 4, "ELF 哈希表 nchain", 链数))
        return;
    结果.哈希桶数 = 桶数;
    结果.哈希链数 = 链数;
    if (桶数 == 0 || 链数 == 0)
    {
        r.问题 ~= format("ELF SysV 哈希表桶数 %s 或链数 %s 为零。", 桶数, 链数);
        return;
    }
    if (桶数 > (ulong.max - 8) / 4 || 链数 > (ulong.max - 8) / 4)
    {
        r.问题 ~= "ELF SysV 哈希表桶数或链数溢出。";
        return;
    }
    const ulong 桶区大小 = cast(ulong)桶数 * 4;
    const ulong 链区大小 = cast(ulong)链数 * 4;
    if (桶区大小 > ulong.max - 8 || 链区大小 > ulong.max - 8 - 桶区大小)
    {
        r.问题 ~= "ELF SysV 哈希表大小溢出。";
        return;
    }
    const ulong 哈希总大小 = 8 + 桶区大小 + 链区大小;
    if (!映射ELF范围(结果, 字节, 哈希地址, 哈希总大小, false,
            "ELF SysV 哈希表", 哈希文件偏移, r.问题))
        return;
    if (桶数 > size_t.max / 4 || 链数 > size_t.max / 4)
    {
        r.问题 ~= "ELF SysV 哈希表过大。";
        return;
    }
    uint[] 桶 = new uint[cast(size_t)桶数];
    uint[] 链 = new uint[cast(size_t)链数];
    foreach (i; 0 .. 桶数)
        if (!r.读u32(哈希文件偏移 + 8 + i * 4, "ELF 哈希桶", 桶[cast(size_t)i]))
            return;
    foreach (i; 0 .. 链数)
        if (!r.读u32(哈希文件偏移 + 8 + 桶区大小 + i * 4, "ELF 哈希链",
                链[cast(size_t)i]))
            return;

    bool[] 已访问 = new bool[cast(size_t)链数];
    foreach (i; 1 .. 链数)
    {
        if (链[cast(size_t)i] >= 链数)
            r.问题 ~= format("ELF SysV 哈希链[%s] 指向越界符号索引 %s。",
                i, 链[cast(size_t)i]);
    }
    foreach (b; 0 .. 桶数)
    {
        uint 当前 = 桶[cast(size_t)b];
        ulong 步数 = 0;
        while (当前 != 0)
        {
            if (当前 >= 链数)
            {
                r.问题 ~= format("ELF SysV 哈希桶[%s] 指向越界符号索引 %s。",
                    b, 当前);
                break;
            }
            if (已访问[cast(size_t)当前])
            {
                r.问题 ~= format("ELF SysV 哈希链存在循环或重复符号索引 %s。",
                    当前);
                break;
            }
            已访问[cast(size_t)当前] = true;
            当前 = 链[cast(size_t)当前];
            步数++;
            if (步数 > 链数)
            {
                r.问题 ~= "ELF SysV 哈希链过长。";
                break;
            }
        }
    }

    // 动态符号表。
    if (链数 > ulong.max / 24)
    {
        r.问题 ~= "ELF 动态符号表大小溢出。";
        return;
    }
    const ulong 符号表大小 = 链数 * 24;
    ulong 符号文件偏移;
    if (!映射ELF范围(结果, 字节, 符号表地址, 符号表大小, false,
            "ELF 动态符号表", 符号文件偏移, r.问题))
        return;
    string[] 符号名 = new string[cast(size_t)链数];
    ushort[] 符号段 = new ushort[cast(size_t)链数];
    foreach (idx; 0 .. 链数)
    {
        const ulong 基 = 符号文件偏移 + idx * 24;
        uint 名称偏移;
        ubyte 信息;
        ushort 段索引;
        ulong 符号值, 符号大小;
        if (!r.读u32(基, "ELF 动态符号 st_name", 名称偏移) ||
            !r.读u8(基 + 4, "ELF 动态符号 st_info", 信息) ||
            !r.读u16(基 + 6, "ELF 动态符号 st_shndx", 段索引) ||
            !r.读u64(基 + 8, "ELF 动态符号 st_value", 符号值) ||
            !r.读u64(基 + 16, "ELF 动态符号 st_size", 符号大小))
            return;
        符号段[cast(size_t)idx] = 段索引;
        if (名称偏移 == 0)
            符号名[cast(size_t)idx] = "";
        else if (名称偏移 >= 字符串表大小)
            r.问题 ~= format("ELF 动态符号[%s] 名称偏移 %s 超过字符串表大小 %s。",
                idx, 名称偏移, 字符串表大小);
        else
        {
            string 名;
            if (r.读零结尾(字符串文件偏移 + 名称偏移, 字符串表大小 - 名称偏移,
                    "ELF 动态符号名", 名))
                符号名[cast(size_t)idx] = 名;
        }

        if (idx == 0)
        {
            if (名称偏移 != 0 || 信息 != 0 || 段索引 != 0 ||
                符号值 != 0 || 符号大小 != 0)
                r.问题 ~= "ELF 动态符号表项 0 不是空项。";
            continue;
        }
        if (段索引 == 0)
        {
            if (符号名[cast(size_t)idx].length == 0)
                r.问题 ~= format("ELF 动态符号[%s] 未定义但缺少名称。", idx);
            else
                结果.动态导入符号 ~= 符号名[cast(size_t)idx];
        }
        if (符号名[cast(size_t)idx].length == 0)
            continue;
        const ulong 期望桶 = ELF名称哈希(符号名[cast(size_t)idx]) % 桶数;
        uint 当前 = 桶[cast(size_t)期望桶];
        bool 已覆盖 = false;
        ulong 步数 = 0;
        while (当前 != 0 && 当前 < 链数 && 步数 <= 链数)
        {
            if (当前 == idx)
            {
                已覆盖 = true;
                break;
            }
            当前 = 链[cast(size_t)当前];
            步数++;
        }
        if (!已覆盖)
            r.问题 ~= format("ELF 动态符号“%s”未被 SysV 哈希表正确覆盖。",
                符号名[cast(size_t)idx]);
    }

    // GLOB_DAT 重定位表。
    if (重定位表大小 == 0 || 重定位表大小 % 24 != 0)
    {
        r.问题 ~= format("ELF DT_RELASZ %s 不是 24 的正整数倍。", 重定位表大小);
        return;
    }
    if (重定位表大小 > ulong.max / 24)
    {
        r.问题 ~= "ELF 重定位表大小溢出。";
        return;
    }
    ulong 重定位文件偏移;
    if (!映射ELF范围(结果, 字节, 重定位地址, 重定位表大小, false,
            "ELF GLOB_DAT 重定位表", 重定位文件偏移, r.问题))
        return;
    const uint 期望类型 = 结果.机器类型 == ELF机器类型.x86_64 ? 6u : 1025u;
    const ulong 重定位项数 = 重定位表大小 / 24;
    foreach (i; 0 .. 重定位项数)
    {
        const ulong 基 = 重定位文件偏移 + i * 24;
        ulong 偏移, 信息, 加数;
        if (!r.读u64(基, "ELF Rela r_offset", 偏移) ||
            !r.读u64(基 + 8, "ELF Rela r_info", 信息) ||
            !r.读u64(基 + 16, "ELF Rela r_addend", 加数))
            return;
        const ulong 符号索引 = 信息 >> 32;
        const uint 类型值 = cast(uint)(信息 & 0xFFFF_FFFFUL);
        结果.重定位类型 = 类型值;
        if (类型值 != 期望类型)
            r.问题 ~= format("ELF 重定位[%s] 类型 %s 不是架构要求的 GLOB_DAT(%s)。",
                i, 类型值, 期望类型);
        if (符号索引 == 0 || 符号索引 >= 链数)
            r.问题 ~= format("ELF 重定位[%s] 符号索引 %s 越界（符号数 %s）。",
                i, 符号索引, 链数);
        else
        {
            const string 名 = 符号名[cast(size_t)符号索引];
            if (名.length == 0)
                r.问题 ~= format("ELF 重定位[%s] 符号缺少名称。", i);
            if (符号段[cast(size_t)符号索引] != 0)
                r.问题 ~= format("ELF 重定位[%s] 符号“%s”不是未定义导入符号。",
                    i, 名);
        }
        ulong 槽文件偏移;
        if (映射ELF范围(结果, 字节, 偏移, 8, true, "ELF GLOB_DAT 目标槽",
                槽文件偏移, r.问题))
        {
            if ((偏移 & 7) != 0)
                r.问题 ~= format("ELF 重定位[%s] 目标地址 0x%x 未按 8 字节对齐。",
                    i, 偏移);
        }
        结果.GLOB_DAT目标地址 ~= 偏移;
        结果.重定位数量++;
    }
}

/// PE32+ 节段条目。
struct PE节段
{
    string 名称;
    uint 虚拟大小;
    uint 虚拟地址;
    uint 原始大小;
    uint 原始偏移;
    uint 特征;
    bool 可执行;
    bool 可写;
    bool 可读;
}

/// PE 导入 DLL 及其按名字导入的函数。
struct 导入DLL
{
    string 名称;
    string[] 函数名;
}

/// PE32+ 解析与校验结果。
struct PE检查结果
{
    uint PE偏移;
    uint COFF头偏移;
    uint 可选头偏移;
    ushort 机器类型;
    ushort 节段数量;
    uint 时间戳;
    ushort 特征;
    ushort 可选头大小;
    ushort 可选头魔数;
    ulong 镜像基址;
    uint 入口RVA;
    uint 节段对齐;
    uint 文件对齐;
    uint 镜像大小;
    uint 头大小;
    ushort 子系统;
    ushort Dll特性;
    ulong 栈预留大小;
    ulong 栈提交大小;
    uint 导入目录RVA;
    uint 导入目录大小;
    uint 重定位目录RVA;
    uint 重定位目录大小;
    bool 存在导入目录;
    bool 存在重定位目录;
    bool 动态基址;
    PE节段[] 节段表;
    导入DLL[] 导入表;
    string[] 问题集;

    bool 通过() const
    {
        return 问题集.length == 0;
    }
}

/// 把 PE RVA 映射为文件偏移，并检查其落在某个节段的原始数据内。
private bool PE映射RVA(const PE检查结果 结果, uint rva, string 用途,
    out ulong 文件偏移, ref string[] 问题)
{
    文件偏移 = 0;
    foreach (s; 结果.节段表)
    {
        ulong 跨度 = s.虚拟大小 > s.原始大小 ? s.虚拟大小 : s.原始大小;
        ulong 结束 = cast(ulong)s.虚拟地址 + 跨度;
        if (cast(ulong)rva >= s.虚拟地址 && cast(ulong)rva < 结束)
        {
            ulong 差 = cast(ulong)rva - s.虚拟地址;
            if (差 >= s.原始大小)
            {
                问题 ~= format("%s RVA 0x%x 位于节段 %s 但超出原始数据大小 %s。",
                    用途, rva, s.名称, s.原始大小);
                return false;
            }
            文件偏移 = cast(ulong)s.原始偏移 + 差;
            return true;
        }
    }
    问题 ~= format("%s RVA 0x%x 不在任何节段虚拟范围内。", 用途, rva);
    return false;
}

private void 解析PE导入(const(ubyte)[] 字节, 字节读取器 r, ref PE检查结果 结果)
{
    if (结果.导入目录RVA == 0 || 结果.导入目录大小 == 0)
        return;
    结果.存在导入目录 = true;
    ulong 当前;
    if (!PE映射RVA(结果, 结果.导入目录RVA, "导入目录", 当前, r.问题))
        return;

    size_t 描述符数 = 0;
    while (true)
    {
        if (描述符数 >= 4096)
        {
            r.问题 ~= "PE 导入目录描述符数量超过上限或缺少全零结束项。";
            break;
        }
        const(ubyte)[] 描述符;
        if (!r.取切片(当前, 20, "PE 导入描述符", 描述符))
            break;
        uint 原始查找表, 时间戳, 转发链, 名称RVA, 查找表;
        if (!r.读u32(当前 + 0, "PE 导入 OriginalFirstThunk", 原始查找表) ||
            !r.读u32(当前 + 4, "PE 导入 TimeDateStamp", 时间戳) ||
            !r.读u32(当前 + 8, "PE 导入 ForwarderChain", 转发链) ||
            !r.读u32(当前 + 12, "PE 导入 Name RVA", 名称RVA) ||
            !r.读u32(当前 + 16, "PE 导入 FirstThunk", 查找表))
            break;
        if (原始查找表 == 0 && 时间戳 == 0 && 转发链 == 0 &&
            名称RVA == 0 && 查找表 == 0)
            break;

        string dll名 = "";
        if (名称RVA == 0)
            r.问题 ~= "PE 导入描述符缺少 DLL 名称 RVA。";
        else
        {
            ulong 名偏移;
            if (PE映射RVA(结果, 名称RVA, "导入 DLL 名称", 名偏移, r.问题))
                r.读零结尾(名偏移, 0, "导入 DLL 名称", dll名);
        }

        string[] 函数名;
        uint 查找RVA = 原始查找表 != 0 ? 原始查找表 : 查找表;
        if (查找RVA == 0)
            r.问题 ~= format("PE 导入描述符“%s”缺少查找表 RVA。", dll名);
        else
        {
            ulong 查找偏移;
            if (PE映射RVA(结果, 查找RVA, "导入查找表", 查找偏移, r.问题))
            {
                foreach (序; 0 .. 100000)
                {
                    ulong 项值;
                    if (!r.读u64(查找偏移 + cast(ulong)序 * 8,
                            "PE 导入查找表项", 项值))
                        break;
                    if (项值 == 0)
                        break;
                    if ((项值 & 0x8000_0000_0000_0000UL) != 0)
                    {
                        uint 序号 = cast(uint)(项值 & 0xFFFF);
                        函数名 ~= format("#%s", 序号);
                        continue;
                    }
                    if (项值 > 0xFFFF_FFFFUL)
                    {
                        r.问题 ~= format("PE 导入名称 RVA 0x%x 超出三十二位范围。", 项值);
                        break;
                    }
                    ulong 名称偏移;
                    if (!PE映射RVA(结果, cast(uint)项值, "导入名称",
                            名称偏移, r.问题))
                        break;
                    string 函数文本;
                    if (!r.读零结尾(名称偏移 + 2, 0, "导入函数名", 函数文本))
                        break;
                    函数名 ~= 函数文本;
                    if (序 == 99999)
                        r.问题 ~= format("PE 导入查找表“%s”缺少零结束项。", dll名);
                }
            }
        }
        结果.导入表 ~= 导入DLL(dll名, 函数名);
        当前 += 20;
        描述符数++;
    }
}

/// 解析并校验 PE32+ 可执行文件。格式非法时在结果的问题集记录具体原因。
PE检查结果 校验PE(const(ubyte)[] 字节)
{
    auto 结果 = PE检查结果.init;
    auto r = new 字节读取器(字节);

    PE检查结果 结束()
    {
        结果.问题集 = r.问题;
        return 结果;
    }

    if (字节.length < 64)
    {
        r.问题 ~= format("PE DOS 头截断：需要 64 字节，实际 %s 字节。", 字节.length);
        return 结束();
    }

    ushort DOS魔数;
    if (!r.读u16(0, "PE DOS 魔数", DOS魔数))
        return 结束();
    if (DOS魔数 != 0x5A4D)
    {
        r.问题 ~= format("PE DOS 魔数错误：0x%x，应为 0x5a4d。", DOS魔数);
        return 结束();
    }

    uint PE偏移;
    if (!r.读u32(0x3C, "PE e_lfanew", PE偏移))
        return 结束();
    结果.PE偏移 = PE偏移;

    ulong 签名偏移 = cast(ulong)PE偏移;
    uint 签名;
    if (!r.读u32(签名偏移, "PE 签名", 签名))
        return 结束();
    if (签名 != 0x00004550)
    {
        r.问题 ~= format("PE 签名错误：0x%x，应为 0x00004550。", 签名);
        return 结束();
    }

    结果.COFF头偏移 = PE偏移 + 4;
    ulong coff = 结果.COFF头偏移;
    if (!r.读u16(coff + 0, "PE COFF Machine", 结果.机器类型) ||
        !r.读u16(coff + 2, "PE COFF NumberOfSections", 结果.节段数量) ||
        !r.读u32(coff + 4, "PE COFF TimeDateStamp", 结果.时间戳) ||
        !r.读u16(coff + 16, "PE COFF SizeOfOptionalHeader", 结果.可选头大小) ||
        !r.读u16(coff + 18, "PE COFF Characteristics", 结果.特征))
        return 结束();

    if (结果.机器类型 != PE机器类型.x86_64 &&
        结果.机器类型 != PE机器类型.arm64)
        r.问题 ~= format("不支持的 PE COFF 机器类型 0x%x（需要 0x8664 或 0xaa64）。",
            结果.机器类型);
    if ((结果.特征 & 0x0002) == 0)
        r.问题 ~= format("PE COFF 特征 0x%x 未设置可执行镜像位 0x0002。", 结果.特征);
    if (结果.节段数量 == 0)
        r.问题 ~= "PE 节段数量为零。";

    结果.可选头偏移 = PE偏移 + 24;
    ulong opt = 结果.可选头偏移;
    if (结果.可选头大小 < 112)
    {
        r.问题 ~= format("PE32+ 可选头大小 %s 小于 112。", 结果.可选头大小);
        return 结束();
    }
    if (!r.读u16(opt + 0, "PE 可选头魔数", 结果.可选头魔数))
        return 结束();
    if (结果.可选头魔数 != 0x20B)
    {
        r.问题 ~= format("PE 可选头魔数 0x%x 不是 PE32+(0x20b)。", 结果.可选头魔数);
        return 结束();
    }
    if (!r.读u32(opt + 16, "PE AddressOfEntryPoint", 结果.入口RVA) ||
        !r.读u64(opt + 24, "PE ImageBase", 结果.镜像基址) ||
        !r.读u32(opt + 32, "PE SectionAlignment", 结果.节段对齐) ||
        !r.读u32(opt + 36, "PE FileAlignment", 结果.文件对齐) ||
        !r.读u32(opt + 56, "PE SizeOfImage", 结果.镜像大小) ||
        !r.读u32(opt + 60, "PE SizeOfHeaders", 结果.头大小) ||
        !r.读u16(opt + 68, "PE Subsystem", 结果.子系统) ||
        !r.读u16(opt + 70, "PE DllCharacteristics", 结果.Dll特性) ||
        !r.读u64(opt + 72, "PE SizeOfStackReserve", 结果.栈预留大小) ||
        !r.读u64(opt + 80, "PE SizeOfStackCommit", 结果.栈提交大小))
        return 结束();

    if (结果.节段对齐 == 0)
        r.问题 ~= "PE 节段对齐为零。";
    if (结果.文件对齐 == 0)
        r.问题 ~= "PE 文件对齐为零。";
    结果.动态基址 = (结果.Dll特性 & 0x0040) != 0;

    uint 目录数量;
    if (!r.读u32(opt + 108, "PE NumberOfRvaAndSizes", 目录数量))
        return 结束();
    ulong 可用目录 = (cast(ulong)结果.可选头大小 - 112) / 8;
    if (目录数量 > 可用目录)
    {
        r.问题 ~= format("PE 数据目录数量 %s 超过可选头可容纳数量 %s。",
            目录数量, 可用目录);
    }
    uint 读取目录数 = 目录数量;
    if (读取目录数 > 16)
        读取目录数 = 16;
    if (读取目录数 > 可用目录)
        读取目录数 = cast(uint)可用目录;
    foreach (i; 0 .. 读取目录数)
    {
        uint 目录RVA, 目录大小;
        ulong 基 = opt + 112 + cast(ulong)i * 8;
        if (!r.读u32(基 + 0, "PE 数据目录 RVA", 目录RVA) ||
            !r.读u32(基 + 4, "PE 数据目录大小", 目录大小))
            break;
        if (i == 1)
        {
            结果.导入目录RVA = 目录RVA;
            结果.导入目录大小 = 目录大小;
        }
        else if (i == 5)
        {
            结果.重定位目录RVA = 目录RVA;
            结果.重定位目录大小 = 目录大小;
        }
    }
    结果.存在重定位目录 = 结果.重定位目录RVA != 0 && 结果.重定位目录大小 != 0;

    ulong 节段表偏移 = opt + 结果.可选头大小;
    if (结果.节段数量 > 0)
    {
        ulong 节段表大小 = cast(ulong)结果.节段数量 * 40;
        if (!r.在范围内(节段表偏移, 节段表大小))
        {
            r.问题 ~= format("PE 节段表越界：偏移 %s，数量 %s。",
                节段表偏移, 结果.节段数量);
        }
        else
        {
            foreach (i; 0 .. 结果.节段数量)
            {
                ulong 基 = 节段表偏移 + cast(ulong)i * 40;
                PE节段 s;
                if (!r.读名称(基 + 0, 8, "PE 节段名称", s.名称) ||
                    !r.读u32(基 + 8, "PE 节段 VirtualSize", s.虚拟大小) ||
                    !r.读u32(基 + 12, "PE 节段 VirtualAddress", s.虚拟地址) ||
                    !r.读u32(基 + 16, "PE 节段 SizeOfRawData", s.原始大小) ||
                    !r.读u32(基 + 20, "PE 节段 PointerToRawData", s.原始偏移) ||
                    !r.读u32(基 + 36, "PE 节段 Characteristics", s.特征))
                    break;
                s.可执行 = (s.特征 & 0x2000_0000) != 0;
                s.可写 = (s.特征 & 0x8000_0000) != 0;
                s.可读 = (s.特征 & 0x4000_0000) != 0;
                if (s.原始大小 > 0 &&
                    !r.在范围内(s.原始偏移, s.原始大小))
                    r.问题 ~= format("PE 节段“%s”原始数据越界：偏移 %s，大小 %s。",
                        s.名称, s.原始偏移, s.原始大小);
                结果.节段表 ~= s;
            }

            if (结果.入口RVA == 0)
                r.问题 ~= "PE 入口 RVA 为零。";
            else
            {
                bool 找到入口 = false;
                bool 入口可执行 = false;
                foreach (s; 结果.节段表)
                {
                    ulong 跨度 = s.虚拟大小 > s.原始大小 ?
                        s.虚拟大小 : s.原始大小;
                    ulong 节结束 = cast(ulong)s.虚拟地址 + 跨度;
                    if (cast(ulong)结果.入口RVA >= s.虚拟地址 &&
                        cast(ulong)结果.入口RVA < 节结束)
                    {
                        找到入口 = true;
                        入口可执行 = s.可执行;
                        break;
                    }
                }
                if (!找到入口)
                    r.问题 ~= format("PE 入口 RVA 0x%x 不在任何节段虚拟范围内。",
                        结果.入口RVA);
                else if (!入口可执行)
                    r.问题 ~= format("PE 入口 RVA 0x%x 所在节段不可执行。",
                        结果.入口RVA);
            }
        }
    }

    解析PE导入(字节, r, 结果);
    return 结束();
}

/// Mach-O 64 节段条目。
struct MachO节
{
    string 节名;
    string 段名;
    ulong 地址;
    ulong 大小;
    uint 文件偏移;
    uint 对齐;
    uint 重定位偏移;
    uint 重定位数量;
    uint 标志;
}

/// Mach-O 64 段条目。
struct MachO段
{
    string 名称;
    ulong 虚拟地址;
    ulong 虚拟大小;
    ulong 文件偏移;
    ulong 文件大小;
    uint 最大保护;
    uint 初始保护;
    uint 标志;
    MachO节[] 节表;
}

/// Mach-O 64 解析与校验结果。
struct MachO检查结果
{
    uint 魔数;
    uint CPU类型;
    uint CPU子类型;
    uint 文件类型;
    uint 装载命令数量;
    uint 装载命令总大小;
    uint 标志;
    MachO段[] 段表;
    bool 存在UNIXTHREAD;
    ulong 入口指令指针;
    ulong 初始栈指针;
    bool 存在MAIN入口;
    ulong MAIN入口偏移;
    bool 存在代码签名;
    uint 代码签名偏移;
    uint 代码签名大小;
    bool 存在代码目录;
    string 代码签名标识符;
    uint 签名标志;
    uint 签名版本;
    uint 签名页大小指数;
    uint 签名页大小;
    uint 签名代码页数;
    ubyte 签名哈希类型;
    ubyte 签名哈希长度;
    ulong 签名代码限制;
    bool 签名哈希匹配;
    string[] 问题集;

    bool 通过() const
    {
        return 问题集.length == 0;
    }
}

private ubyte[32] 计算SHA256(const(ubyte)[] 数据)
{
    SHA256 哈希;
    哈希.start();
    哈希.put(数据);
    return 哈希.finish();
}

private void 解析CodeDirectory(const(ubyte)[] 字节, 字节读取器 r,
    ref MachO检查结果 结果, ulong 起始, ulong 可用长度, bool 校验签名)
{
    if (可用长度 < 44)
    {
        r.问题 ~= format("代码签名 CodeDirectory 截断：长度 %s 小于 44。", 可用长度);
        return;
    }

    uint 魔数, 目录长度;
    if (!r.读大端u32(起始 + 0, "CodeDirectory magic", 魔数) ||
        !r.读大端u32(起始 + 4, "CodeDirectory length", 目录长度))
        return;
    if (魔数 != MachO常量.CodeDirectory魔数)
    {
        r.问题 ~= format("代码签名 CodeDirectory 魔数 0x%x 错误。", 魔数);
        return;
    }
    if (目录长度 < 44 || 目录长度 > 可用长度)
    {
        r.问题 ~= format("代码签名 CodeDirectory 长度 %s 不合法（可用 %s）。",
            目录长度, 可用长度);
        return;
    }
    if (!r.在范围内(起始, 目录长度))
        return;

    uint 版本, 标志, 哈希偏移, 标识符偏移, 特殊槽数, 代码槽数, 代码限制;
    if (!r.读大端u32(起始 + 8, "CodeDirectory version", 版本) ||
        !r.读大端u32(起始 + 12, "CodeDirectory flags", 标志) ||
        !r.读大端u32(起始 + 16, "CodeDirectory hashOffset", 哈希偏移) ||
        !r.读大端u32(起始 + 20, "CodeDirectory identOffset", 标识符偏移) ||
        !r.读大端u32(起始 + 24, "CodeDirectory nSpecialSlots", 特殊槽数) ||
        !r.读大端u32(起始 + 28, "CodeDirectory nCodeSlots", 代码槽数) ||
        !r.读大端u32(起始 + 32, "CodeDirectory codeLimit", 代码限制))
        return;

    ubyte 哈希长度, 哈希类型, 平台, 页指数;
    if (!r.读u8(起始 + 36, "CodeDirectory hashSize", 哈希长度) ||
        !r.读u8(起始 + 37, "CodeDirectory hashType", 哈希类型) ||
        !r.读u8(起始 + 38, "CodeDirectory platform", 平台) ||
        !r.读u8(起始 + 39, "CodeDirectory pageSize", 页指数))
        return;

    ulong 规范头长 = 44;
    if (版本 >= 0x20100)
        规范头长 = 48;
    if (版本 >= 0x20200)
        规范头长 = 52;
    if (版本 >= 0x20300)
        规范头长 = 64;
    if (版本 >= 0x20400)
        规范头长 = 88;
    if (目录长度 < 规范头长)
    {
        r.问题 ~= format("CodeDirectory 版本 0x%x 需要至少 %s 字节头，实际 %s。",
            版本, 规范头长, 目录长度);
        return;
    }

    ulong 代码限制64 = 0;
    if (版本 >= 0x20300)
    {
        if (!r.读大端u64(起始 + 56, "CodeDirectory codeLimit64", 代码限制64))
            return;
    }
    ulong 实际代码限制 = 版本 >= 0x20300 && 代码限制64 != 0 ?
        代码限制64 : 代码限制;

    结果.存在代码目录 = true;
    结果.签名标志 = 标志;
    结果.签名版本 = 版本;
    结果.签名页大小指数 = 页指数;
    结果.签名代码页数 = 代码槽数;
    结果.签名哈希类型 = 哈希类型;
    结果.签名哈希长度 = 哈希长度;
    结果.签名代码限制 = 实际代码限制;

    if (哈希类型 != 2)
        r.问题 ~= format("CodeDirectory 哈希类型 %s 不是 SHA-256(2)。", 哈希类型);
    if (哈希长度 != 32)
        r.问题 ~= format("CodeDirectory SHA-256 哈希长度 %s 不是 32。", 哈希长度);

    if (页指数 == 0 || 页指数 > 30)
    {
        r.问题 ~= format("CodeDirectory 页大小指数 %s 不合法。", 页指数);
        结果.签名页大小 = 0;
    }
    else
    {
        结果.签名页大小 = 1u << 页指数;
    }

    if (标识符偏移 >= 目录长度)
        r.问题 ~= format("CodeDirectory 标识符偏移 %s 超出目录长度 %s。",
            标识符偏移, 目录长度);
    else
    {
        string 标识符;
        if (r.读零结尾(起始 + 标识符偏移, 目录长度 - 标识符偏移,
                "代码签名标识符", 标识符))
        {
            结果.代码签名标识符 = 标识符;
            if (标识符.length == 0)
                r.问题 ~= "代码签名标识符为空。";
        }
    }

    if (哈希长度 == 0)
    {
        r.问题 ~= "CodeDirectory 哈希长度为零。";
        return;
    }
    if (特殊槽数 > 目录长度 / 哈希长度 ||
        代码槽数 > 目录长度 / 哈希长度 ||
        哈希偏移 > 目录长度)
    {
        r.问题 ~= "CodeDirectory 哈希槽数量越界。";
        return;
    }
    ulong 特殊区 = cast(ulong)特殊槽数 * 哈希长度;
    ulong 代码区 = cast(ulong)代码槽数 * 哈希长度;
    if (哈希偏移 < 特殊区 || 哈希偏移 + 代码区 > 目录长度)
    {
        r.问题 ~= format("CodeDirectory 哈希数组越界：偏移 %s，特殊槽 %s，代码槽 %s。",
            哈希偏移, 特殊槽数, 代码槽数);
        return;
    }

    if (实际代码限制 == 0)
        r.问题 ~= "CodeDirectory codeLimit 为零。";
    else if (实际代码限制 > 字节.length)
        r.问题 ~= format("CodeDirectory codeLimit %s 超出文件长度 %s。",
            实际代码限制, 字节.length);
    else if (结果.签名页大小 != 0)
    {
        ulong 页大小 = 结果.签名页大小;
        ulong 应有槽数 = (实际代码限制 + 页大小 - 1) / 页大小;
        if (应有槽数 != 代码槽数)
            r.问题 ~= format("CodeDirectory 代码槽数 %s 与 codeLimit %s 和页大小 %s 不符（应为 %s）。",
                代码槽数, 实际代码限制, 页大小, 应有槽数);
    }

    if (!校验签名)
        return;
    if (哈希类型 != 2 || 哈希长度 != 32 || 结果.签名页大小 == 0)
        return;
    if (实际代码限制 == 0 || 实际代码限制 > 字节.length)
        return;

    bool 全部匹配 = true;
    ulong 不匹配数 = 0;
    ulong 首个不匹配 = 0;
    ulong 页大小 = 结果.签名页大小;
    foreach (i; 0 .. 代码槽数)
    {
        ulong 页起点 = cast(ulong)i * 页大小;
        if (页起点 >= 实际代码限制)
            break;
        ulong 页长 = 实际代码限制 - 页起点;
        if (页长 > 页大小)
            页长 = 页大小;
        auto 页字节 = 字节[cast(size_t)页起点 .. cast(size_t)(页起点 + 页长)];
        auto 摘要 = 计算SHA256(页字节);
        ulong 存储偏移 = 起始 + 哈希偏移 + cast(ulong)i * 32;
        const(ubyte)[] 存储切片;
        if (!r.取切片(存储偏移, 32, "代码签名页面哈希", 存储切片))
        {
            全部匹配 = false;
            break;
        }
        foreach (k; 0 .. 32)
        {
            if (摘要[k] != 存储切片[k])
            {
                全部匹配 = false;
                不匹配数++;
                if (不匹配数 == 1)
                    首个不匹配 = i + 1;
                break;
            }
        }
    }
    结果.签名哈希匹配 = 全部匹配;
    if (!全部匹配)
        r.问题 ~= format("代码签名 SHA-256 页面哈希不匹配：共 %s 页不匹配，首个为第 %s 页。",
            不匹配数, 首个不匹配);
}

private void 解析MachO签名(const(ubyte)[] 字节, 字节读取器 r,
    ref MachO检查结果 结果, bool 校验签名)
{
    ulong 起始 = 结果.代码签名偏移;
    ulong 区域大小 = 结果.代码签名大小;
    if (!r.在范围内(起始, 区域大小))
        return;
    if (区域大小 < 12)
    {
        r.问题 ~= format("代码签名 SuperBlob 截断：大小 %s 小于 12。", 区域大小);
        return;
    }

    uint 魔数, 总长, 项数;
    if (!r.读大端u32(起始 + 0, "SuperBlob magic", 魔数) ||
        !r.读大端u32(起始 + 4, "SuperBlob length", 总长) ||
        !r.读大端u32(起始 + 8, "SuperBlob count", 项数))
        return;
    if (魔数 != MachO常量.SuperBlob魔数)
    {
        r.问题 ~= format("代码签名 SuperBlob 魔数 0x%x 错误。", 魔数);
        return;
    }
    if (总长 < 12 || 总长 > 区域大小)
    {
        r.问题 ~= format("代码签名 SuperBlob 总长 %s 不合法（区域 %s）。",
            总长, 区域大小);
        return;
    }
    if (!r.在范围内(起始, 总长))
        return;
    if (项数 > (cast(ulong)总长 - 12) / 8)
    {
        r.问题 ~= format("代码签名 SuperBlob 索引项数量 %s 超出长度 %s。",
            项数, 总长);
        return;
    }

    bool 找到目录 = false;
    foreach (i; 0 .. 项数)
    {
        ulong 索引偏移 = 起始 + 12 + cast(ulong)i * 8;
        uint 槽类型, 目录偏移;
        if (!r.读大端u32(索引偏移 + 0, "SuperBlob 索引类型", 槽类型) ||
            !r.读大端u32(索引偏移 + 4, "SuperBlob 索引偏移", 目录偏移))
            return;
        if (目录偏移 + 8 > 总长)
        {
            r.问题 ~= format("SuperBlob 第 %s 项偏移 %s 超出总长 %s。",
                i, 目录偏移, 总长);
            continue;
        }
        uint 目录魔数, 目录长度;
        if (!r.读大端u32(起始 + 目录偏移, "SuperBlob 子块魔数", 目录魔数) ||
            !r.读大端u32(起始 + 目录偏移 + 4, "SuperBlob 子块长度", 目录长度))
            continue;
        if (目录长度 < 8 || cast(ulong)目录偏移 + 目录长度 > 总长)
        {
            r.问题 ~= format("SuperBlob 第 %s 项子块长度 %s 越界。", i, 目录长度);
            continue;
        }
        if (槽类型 == 0 || 目录魔数 == MachO常量.CodeDirectory魔数)
        {
            if (找到目录)
                continue;
            找到目录 = true;
            解析CodeDirectory(字节, r, 结果, 起始 + 目录偏移,
                总长 - 目录偏移, 校验签名);
        }
    }
    if (!找到目录)
        r.问题 ~= "代码签名 SuperBlob 中缺少 CodeDirectory。";
}

/// 解析并校验 Mach-O 64 可执行文件。校验签名时核对 SuperBlob、CodeDirectory 与页面哈希。
MachO检查结果 校验MachO(const(ubyte)[] 字节, bool 校验签名 = true)
{
    auto 结果 = MachO检查结果.init;
    auto r = new 字节读取器(字节);

    MachO检查结果 结束()
    {
        结果.问题集 = r.问题;
        return 结果;
    }

    if (字节.length < 32)
    {
        r.问题 ~= format("Mach-O 头截断：需要 32 字节，实际 %s 字节。", 字节.length);
        return 结束();
    }
    if (!r.读u32(0, "Mach-O magic", 结果.魔数) ||
        !r.读u32(4, "Mach-O cputype", 结果.CPU类型) ||
        !r.读u32(8, "Mach-O cpusubtype", 结果.CPU子类型) ||
        !r.读u32(12, "Mach-O filetype", 结果.文件类型) ||
        !r.读u32(16, "Mach-O ncmds", 结果.装载命令数量) ||
        !r.读u32(20, "Mach-O sizeofcmds", 结果.装载命令总大小) ||
        !r.读u32(24, "Mach-O flags", 结果.标志))
        return 结束();

    if (结果.魔数 != MachO常量.魔数64)
    {
        r.问题 ~= format("Mach-O 魔数 0x%x 错误，应为 0xfeedfacf（64 位小端）。",
            结果.魔数);
        return 结束();
    }
    if (结果.CPU类型 != MachO常量.CPU_X86_64 &&
        结果.CPU类型 != MachO常量.CPU_ARM64)
        r.问题 ~= format("不支持的 Mach-O CPU 类型 0x%x。", 结果.CPU类型);
    if (结果.文件类型 != MachO常量.文件类型可执行)
        r.问题 ~= format("Mach-O 文件类型 %s 不是 MH_EXECUTE(2)。", 结果.文件类型);

    ulong 命令区终点 = 32UL + 结果.装载命令总大小;
    if (!r.在范围内(32, 结果.装载命令总大小))
    {
        r.问题 ~= format("Mach-O 装载命令区越界：偏移 32，长度 %s。",
            结果.装载命令总大小);
        return 结束();
    }

    ulong 当前 = 32;
    uint 已读命令 = 0;
    bool 签名区域有效 = false;
    ulong 签名偏移 = 0, 签名大小 = 0;
    foreach (i; 0 .. 结果.装载命令数量)
    {
        if (!r.在范围内(当前, 8))
        {
            r.问题 ~= format("Mach-O 第 %s 条装载命令头越界。", i);
            break;
        }
        uint 命令, 命令大小;
        if (!r.读u32(当前 + 0, "Mach-O 装载命令 cmd", 命令) ||
            !r.读u32(当前 + 4, "Mach-O 装载命令 cmdsize", 命令大小))
            break;
        if (命令大小 < 8)
        {
            r.问题 ~= format("Mach-O 第 %s 条装载命令大小 %s 小于 8。", i, 命令大小);
            break;
        }
        if (当前 > 命令区终点 || 命令大小 > 命令区终点 - 当前)
        {
            r.问题 ~= format("Mach-O 第 %s 条装载命令大小 %s 超出 sizeofcmds。",
                i, 命令大小);
            break;
        }

        if (命令 == MachO常量.LC_SEGMENT_64)
        {
            if (命令大小 < 72)
            {
                r.问题 ~= format("Mach-O LC_SEGMENT_64 第 %s 条命令大小 %s 小于 72。",
                    i, 命令大小);
            }
            else
            {
                MachO段 段;
                if (!r.读名称(当前 + 8, 16, "Mach-O 段名", 段.名称) ||
                    !r.读u64(当前 + 24, "Mach-O 段 vmaddr", 段.虚拟地址) ||
                    !r.读u64(当前 + 32, "Mach-O 段 vmsize", 段.虚拟大小) ||
                    !r.读u64(当前 + 40, "Mach-O 段 fileoff", 段.文件偏移) ||
                    !r.读u64(当前 + 48, "Mach-O 段 filesize", 段.文件大小) ||
                    !r.读u32(当前 + 56, "Mach-O 段 maxprot", 段.最大保护) ||
                    !r.读u32(当前 + 60, "Mach-O 段 initprot", 段.初始保护))
                {
                    break;
                }
                uint 节数, 段标志;
                if (!r.读u32(当前 + 64, "Mach-O 段 nsects", 节数) ||
                    !r.读u32(当前 + 68, "Mach-O 段 flags", 段标志))
                    break;
                段.标志 = 段标志;
                if (段.文件大小 > 0 && !r.在范围内(段.文件偏移, 段.文件大小))
                    r.问题 ~= format("Mach-O 段“%s”文件范围越界：偏移 %s，大小 %s。",
                        段.名称, 段.文件偏移, 段.文件大小);
                if (节数 > (命令大小 - 72) / 80)
                {
                    r.问题 ~= format("Mach-O 段“%s”节数量 %s 超出命令大小 %s。",
                        段.名称, 节数, 命令大小);
                }
                else
                {
                    foreach (j; 0 .. 节数)
                    {
                        ulong 节基 = 当前 + 72 + cast(ulong)j * 80;
                        MachO节 节;
                        if (!r.读名称(节基 + 0, 16, "Mach-O 节名", 节.节名) ||
                            !r.读名称(节基 + 16, 16, "Mach-O 节段名", 节.段名) ||
                            !r.读u64(节基 + 32, "Mach-O 节 addr", 节.地址) ||
                            !r.读u64(节基 + 40, "Mach-O 节 size", 节.大小) ||
                            !r.读u32(节基 + 48, "Mach-O 节 offset", 节.文件偏移) ||
                            !r.读u32(节基 + 52, "Mach-O 节 align", 节.对齐) ||
                            !r.读u32(节基 + 56, "Mach-O 节 reloff", 节.重定位偏移) ||
                            !r.读u32(节基 + 60, "Mach-O 节 nreloc", 节.重定位数量) ||
                            !r.读u32(节基 + 64, "Mach-O 节 flags", 节.标志))
                        {
                            段.节表 = null;
                            break;
                        }
                        uint 节类型 = 节.标志 & 0xFF;
                        bool 零填充 = 节类型 == 1 || 节类型 == 0xC || 节类型 == 0x12;
                        if (!零填充 && 节.大小 > 0 &&
                            !r.在范围内(节.文件偏移, 节.大小))
                            r.问题 ~= format("Mach-O 节“%s·%s”文件范围越界：偏移 %s，大小 %s。",
                                节.段名, 节.节名, 节.文件偏移, 节.大小);
                        段.节表 ~= 节;
                    }
                }
                结果.段表 ~= 段;
            }
        }
        else if (命令 == MachO常量.LC_UNIXTHREAD)
        {
            if (命令大小 < 16)
            {
                r.问题 ~= format("Mach-O LC_UNIXTHREAD 第 %s 条命令大小 %s 小于 16。",
                    i, 命令大小);
            }
            else
            {
                uint 风格, 计数;
                if (!r.读u32(当前 + 8, "LC_UNIXTHREAD flavor", 风格) ||
                    !r.读u32(当前 + 12, "LC_UNIXTHREAD count", 计数))
                    break;
                结果.存在UNIXTHREAD = true;
                ulong 状态偏移 = 当前 + 16;
                ulong 状态可用 = 命令大小 - 16;
                if (结果.CPU类型 == MachO常量.CPU_X86_64)
                {
                    if (风格 != 4)
                        r.问题 ~= format("Mach-O x86_64 LC_UNIXTHREAD flavor %s 不是 4。", 风格);
                    if (计数 < 42)
                        r.问题 ~= format("Mach-O x86_64 LC_UNIXTHREAD count %s 小于 42。", 计数);
                    if (状态可用 < 168)
                        r.问题 ~= "Mach-O x86_64 LC_UNIXTHREAD 状态区小于 168 字节。";
                    else if (风格 == 4 && 计数 >= 42)
                    {
                        if (!r.读u64(状态偏移 + 7 * 8, "LC_UNIXTHREAD rsp", 结果.初始栈指针) ||
                            !r.读u64(状态偏移 + 16 * 8, "LC_UNIXTHREAD rip", 结果.入口指令指针))
                            break;
                    }
                }
                else if (结果.CPU类型 == MachO常量.CPU_ARM64)
                {
                    if (风格 != 6)
                        r.问题 ~= format("Mach-O arm64 LC_UNIXTHREAD flavor %s 不是 6。", 风格);
                    if (计数 < 68)
                        r.问题 ~= format("Mach-O arm64 LC_UNIXTHREAD count %s 小于 68。", 计数);
                    if (状态可用 < 272)
                        r.问题 ~= "Mach-O arm64 LC_UNIXTHREAD 状态区小于 272 字节。";
                    else if (风格 == 6 && 计数 >= 68)
                    {
                        if (!r.读u64(状态偏移 + 31 * 8, "LC_UNIXTHREAD sp", 结果.初始栈指针) ||
                            !r.读u64(状态偏移 + 32 * 8, "LC_UNIXTHREAD pc", 结果.入口指令指针))
                            break;
                    }
                }
            }
        }
        else if (命令 == MachO常量.LC_CODE_SIGNATURE)
        {
            if (命令大小 < 16)
            {
                r.问题 ~= format("Mach-O LC_CODE_SIGNATURE 第 %s 条命令大小 %s 小于 16。",
                    i, 命令大小);
            }
            else
            {
                uint 数据偏移, 数据大小;
                if (!r.读u32(当前 + 8, "LC_CODE_SIGNATURE dataoff", 数据偏移) ||
                    !r.读u32(当前 + 12, "LC_CODE_SIGNATURE datasize", 数据大小))
                    break;
                结果.存在代码签名 = true;
                结果.代码签名偏移 = 数据偏移;
                结果.代码签名大小 = 数据大小;
                if (r.在范围内(数据偏移, 数据大小))
                {
                    签名区域有效 = true;
                    签名偏移 = 数据偏移;
                    签名大小 = 数据大小;
                }
                else
                    r.问题 ~= format("Mach-O LC_CODE_SIGNATURE 范围越界：偏移 %s，大小 %s。",
                        数据偏移, 数据大小);
            }
        }
        else if (命令 == MachO常量.LC_MAIN)
        {
            if (命令大小 < 24)
                r.问题 ~= format("Mach-O LC_MAIN 第 %s 条命令大小 %s 小于 24。", i, 命令大小);
            else
            {
                ulong 入口偏移;
                if (!r.读u64(当前 + 8, "LC_MAIN entryoff", 入口偏移))
                    break;
                结果.存在MAIN入口 = true;
                结果.MAIN入口偏移 = 入口偏移;
            }
        }

        当前 += 命令大小;
        已读命令 = i + 1;
    }
    if (已读命令 == 结果.装载命令数量 && 当前 != 命令区终点)
        r.问题 ~= format("Mach-O 装载命令解析结束偏移 %s 与 sizeofcmds 终点 %s 不一致。",
            当前, 命令区终点);

    if (结果.存在代码签名 && 签名区域有效)
        解析MachO签名(字节, r, 结果, 校验签名);

    return 结束();
}
