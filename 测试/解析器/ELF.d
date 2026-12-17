module 测试.解析器.ELF;

import std.format : format;

import 测试.解析器.字节读取;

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
