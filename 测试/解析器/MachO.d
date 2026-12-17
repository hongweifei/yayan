module 测试.解析器.MachO;

import std.digest.sha : SHA256;
import std.format : format;

import 测试.解析器.字节读取;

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
