module 测试.解析器.PE;

import std.format : format;

import 测试.解析器.字节读取;

/// PE COFF 机器类型。
enum PE机器类型 : ushort
{
    x86_64 = 0x8664,
    arm64 = 0xAA64,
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
