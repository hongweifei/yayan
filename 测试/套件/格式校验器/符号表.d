module 测试.套件.格式校验器.符号表;

/// 供测试使用的 ELF / PE / Mach-O 节区表与符号表读取器。

private void 检查范围(const(ubyte)[] 数据, ulong 偏移, ulong 长度, string 上下文)
{
    if (偏移 > cast(ulong)数据.length ||
        长度 > cast(ulong)数据.length - 偏移)
        throw new Exception("格式校验器：" ~ 上下文 ~ "越界。");
}

private ushort 读u16(const(ubyte)[] 数据, ulong 偏移)
{
    检查范围(数据, 偏移, 2, "u16");
    return cast(ushort)(cast(ushort)数据[cast(size_t)偏移] |
        (cast(ushort)数据[cast(size_t)偏移 + 1] << 8));
}

private uint 读u32(const(ubyte)[] 数据, ulong 偏移)
{
    检查范围(数据, 偏移, 4, "u32");
    uint 值;
    foreach (i; 0 .. 4)
        值 |= cast(uint)数据[cast(size_t)偏移 + i] << (8 * i);
    return 值;
}

private ulong 读u64(const(ubyte)[] 数据, ulong 偏移)
{
    检查范围(数据, 偏移, 8, "u64");
    ulong 值;
    foreach (i; 0 .. 8)
        值 |= cast(ulong)数据[cast(size_t)偏移 + i] << (8 * i);
    return 值;
}

private string 读取字符串(const(ubyte)[] 数据, ulong 起始, ulong 上限,
    string 上下文)
{
    if (起始 >= 上限 || 上限 > cast(ulong)数据.length)
        throw new Exception("格式校验器：" ~ 上下文 ~ "字符串偏移越界。");
    ulong 结束 = 起始;
    while (结束 < 上限 && 数据[cast(size_t)结束] != 0)
        结束++;
    if (结束 >= 上限)
        throw new Exception("格式校验器：" ~ 上下文 ~ "字符串缺少零终止。");
    char[] 缓冲;
    foreach (i; 起始 .. 结束)
        缓冲 ~= cast(char)数据[cast(size_t)i];
    return 缓冲.idup;
}

/// ELF64 节区头解析结果。
struct ELF节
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

/// ELF64 符号表条目。
struct ELF符号
{
    string 名称;
    uint 名称偏移;
    ubyte 信息;
    ubyte 绑定;
    ubyte 类型;
    ushort 节索引;
    ulong 值;
    ulong 大小;
}

/// ELF64 节区、符号表与字符串表解析结果。
struct ELF节解析结果
{
    ulong 节头表偏移;
    ELF节[] 节表;
    ELF符号[] 符号表;
    uint 符号表节索引;
    uint 字符串表节索引;
    ulong 首非本地符号;
    ubyte[] 字符串表数据;
    ubyte[] 节名字符串表数据;
}

/// 解析 ELF64 节区头、.shstrtab、.symtab 与 .strtab。
ELF节解析结果 解析ELF符号表(const(ubyte)[] 字节)
{
    ELF节解析结果 结果;
    const ulong 节表偏移 = 读u64(字节, 40);
    const ushort 节表项大小 = 读u16(字节, 58);
    const ushort 节表数量 = 读u16(字节, 60);
    const ushort 节名表下标 = 读u16(字节, 62);
    结果.节头表偏移 = 节表偏移;
    if (节表偏移 == 0 || 节表数量 == 0 || 节表项大小 != 64)
        throw new Exception("格式校验器：ELF 节区头表字段无效。");
    if (节名表下标 >= 节表数量)
        throw new Exception("格式校验器：ELF 节名表下标越界。");
    检查范围(字节, 节表偏移, cast(ulong)节表数量 * 64, "ELF 节区头表");

    uint[] 名称偏移;
    foreach (i; 0 .. 节表数量)
    {
        const ulong 基 = 节表偏移 + cast(ulong)i * 64;
        ELF节 节;
        名称偏移 ~= 读u32(字节, 基 + 0);
        节.类型 = 读u32(字节, 基 + 4);
        节.标志 = 读u64(字节, 基 + 8);
        节.地址 = 读u64(字节, 基 + 16);
        节.偏移 = 读u64(字节, 基 + 24);
        节.大小 = 读u64(字节, 基 + 32);
        节.链接 = 读u32(字节, 基 + 40);
        节.信息 = 读u32(字节, 基 + 44);
        节.对齐 = 读u64(字节, 基 + 48);
        节.项大小 = 读u64(字节, 基 + 56);
        if (节.类型 != 8 && 节.大小 > 0)
            检查范围(字节, 节.偏移, 节.大小, "ELF 节区内容");
        结果.节表 ~= 节;
    }

    const ELF节 节名节 = 结果.节表[节名表下标];
    检查范围(字节, 节名节.偏移, 节名节.大小, "ELF .shstrtab");
    结果.节名字符串表数据 = 字节[cast(size_t)节名节.偏移 ..
        cast(size_t)(节名节.偏移 + 节名节.大小)].dup;
    foreach (i, 偏移; 名称偏移)
    {
        if (偏移 == 0)
            结果.节表[i].名称 = "";
        else
            结果.节表[i].名称 = 读取字符串(字节, 节名节.偏移 + 偏移,
                节名节.偏移 + 节名节.大小, "ELF 节名");
    }

    foreach (i, 节; 结果.节表)
    {
        if (节.名称 != ".symtab")
            continue;
        结果.符号表节索引 = cast(uint)i;
        结果.字符串表节索引 = 节.链接;
        结果.首非本地符号 = 节.信息;
        if (节.链接 >= 结果.节表.length)
            throw new Exception("格式校验器：ELF .symtab 链接字符串表越界。");
        if (节.项大小 != 24 || 节.大小 % 24 != 0)
            throw new Exception("格式校验器：ELF .symtab 项大小无效。");
        const ELF节 字符串节 = 结果.节表[节.链接];
        检查范围(字节, 字符串节.偏移, 字符串节.大小, "ELF .strtab");
        结果.字符串表数据 = 字节[cast(size_t)字符串节.偏移 ..
            cast(size_t)(字符串节.偏移 + 字符串节.大小)].dup;
        const ulong 符号数 = 节.大小 / 24;
        foreach (n; 0 .. 符号数)
        {
            const ulong 基 = 节.偏移 + n * 24;
            ELF符号 符号;
            符号.名称偏移 = 读u32(字节, 基 + 0);
            符号.信息 = 字节[cast(size_t)(基 + 4)];
            符号.绑定 = cast(ubyte)(符号.信息 >> 4);
            符号.类型 = cast(ubyte)(符号.信息 & 0x0F);
            符号.节索引 = 读u16(字节, 基 + 6);
            符号.值 = 读u64(字节, 基 + 8);
            符号.大小 = 读u64(字节, 基 + 16);
            if (符号.名称偏移 == 0)
                符号.名称 = "";
            else
                符号.名称 = 读取字符串(字节, 字符串节.偏移 + 符号.名称偏移,
                    字符串节.偏移 + 字符串节.大小, "ELF 符号名");
            结果.符号表 ~= 符号;
        }
        break;
    }
    return 结果;
}

/// PE COFF 符号条目。
struct PE符号
{
    string 名称;
    ubyte[8] 原始名称;
    bool 长名称;
    uint 名称偏移;
    uint 值;
    ushort 节号;
    ushort 类型;
    ubyte 存储类;
    ubyte 辅助符号数;
}

/// PE COFF 符号表与字符串表解析结果。
struct PE符号解析结果
{
    uint 符号表偏移;
    uint 符号数;
    ubyte[] 字符串表;
    PE符号[] 符号表;
}

/// 解析 PE32+ COFF 符号表、字符串表与指针/计数。
PE符号解析结果 解析PE符号表(const(ubyte)[] 字节)
{
    PE符号解析结果 结果;
    const uint pe偏移 = 读u32(字节, 0x3C);
    const ulong coff偏移 = cast(ulong)pe偏移 + 4;
    结果.符号表偏移 = 读u32(字节, coff偏移 + 8);
    结果.符号数 = 读u32(字节, coff偏移 + 12);
    if (结果.符号数 == 0)
    {
        if (结果.符号表偏移 != 0)
            throw new Exception("格式校验器：PE 空符号表仍设置符号表指针。");
        return 结果;
    }
    if (结果.符号表偏移 == 0)
        throw new Exception("格式校验器：PE 有符号但符号表指针为零。");
    检查范围(字节, 结果.符号表偏移, cast(ulong)结果.符号数 * 18, "PE 符号表");
    const ulong 字符串表起点 = cast(ulong)结果.符号表偏移 +
        cast(ulong)结果.符号数 * 18;
    const uint 字符串表长度 = 读u32(字节, 字符串表起点);
    if (字符串表长度 < 4)
        throw new Exception("格式校验器：PE 字符串表长度小于 4。");
    检查范围(字节, 字符串表起点, 字符串表长度, "PE 字符串表");
    结果.字符串表 = 字节[cast(size_t)字符串表起点 ..
        cast(size_t)(字符串表起点 + 字符串表长度)].dup;

    foreach (i; 0 .. 结果.符号数)
    {
        const ulong 基 = cast(ulong)结果.符号表偏移 + cast(ulong)i * 18;
        PE符号 符号;
        符号.原始名称[] = 字节[cast(size_t)基 .. cast(size_t)(基 + 8)];
        const uint 前四 = 读u32(字节, 基);
        const uint 后四 = 读u32(字节, 基 + 4);
        if (前四 == 0 && 后四 != 0)
        {
            符号.长名称 = true;
            符号.名称偏移 = 后四;
            if (后四 < 4 || 后四 >= 字符串表长度)
                throw new Exception("格式校验器：PE 长符号名称偏移无效。");
            符号.名称 = 读取字符串(字节, 字符串表起点 + 后四,
                字符串表起点 + 字符串表长度, "PE 符号名");
        }
        else
        {
            char[] 缓冲;
            foreach (k; 0 .. 8)
            {
                if (符号.原始名称[k] == 0)
                    break;
                缓冲 ~= cast(char)符号.原始名称[k];
            }
            符号.名称 = 缓冲.idup;
        }
        符号.值 = 读u32(字节, 基 + 8);
        符号.节号 = 读u16(字节, 基 + 12);
        符号.类型 = 读u16(字节, 基 + 14);
        符号.存储类 = 字节[cast(size_t)(基 + 16)];
        符号.辅助符号数 = 字节[cast(size_t)(基 + 17)];
        结果.符号表 ~= 符号;
    }
    return 结果;
}

/// Mach-O nlist_64 符号条目。
struct MachO符号
{
    string 名称;
    uint 名称偏移;
    ubyte 类型;
    ubyte 节号;
    ushort 描述;
    ulong 值;
}

/// Mach-O LC_SYMTAB / LC_DYSYMTAB / 符号表解析结果。
struct MachO符号解析结果
{
    bool 有符号表;
    bool 有动态符号表;
    uint 符号表偏移;
    uint 符号数;
    uint 字符串表偏移;
    uint 字符串表大小;
    uint 本地起始;
    uint 本地数量;
    uint 外部定义起始;
    uint 外部定义数量;
    uint 未定义起始;
    uint 未定义数量;
    ubyte[] 字符串表;
    MachO符号[] 符号表;
}

/// 解析 Mach-O 装载命令中的 LC_SYMTAB、LC_DYSYMTAB 与 nlist_64 符号表。
MachO符号解析结果 解析MachO符号表(const(ubyte)[] 字节)
{
    MachO符号解析结果 结果;
    const uint 命令数 = 读u32(字节, 16);
    ulong 当前 = 32;
    foreach (i; 0 .. 命令数)
    {
        const uint 命令 = 读u32(字节, 当前);
        const uint 大小 = 读u32(字节, 当前 + 4);
        if (大小 < 8)
            throw new Exception("格式校验器：Mach-O 装载命令大小无效。");
        if (命令 == 0x2) // LC_SYMTAB
        {
            结果.有符号表 = true;
            结果.符号表偏移 = 读u32(字节, 当前 + 8);
            结果.符号数 = 读u32(字节, 当前 + 12);
            结果.字符串表偏移 = 读u32(字节, 当前 + 16);
            结果.字符串表大小 = 读u32(字节, 当前 + 20);
        }
        else if (命令 == 0xB) // LC_DYSYMTAB
        {
            结果.有动态符号表 = true;
            结果.本地起始 = 读u32(字节, 当前 + 8);
            结果.本地数量 = 读u32(字节, 当前 + 12);
            结果.外部定义起始 = 读u32(字节, 当前 + 16);
            结果.外部定义数量 = 读u32(字节, 当前 + 20);
            结果.未定义起始 = 读u32(字节, 当前 + 24);
            结果.未定义数量 = 读u32(字节, 当前 + 28);
        }
        当前 += 大小;
    }
    if (!结果.有符号表)
        return 结果;
    检查范围(字节, 结果.符号表偏移, cast(ulong)结果.符号数 * 16, "Mach-O 符号表");
    检查范围(字节, 结果.字符串表偏移, 结果.字符串表大小, "Mach-O 字符串表");
    结果.字符串表 = 字节[cast(size_t)结果.字符串表偏移 ..
        cast(size_t)(结果.字符串表偏移 + 结果.字符串表大小)].dup;
    foreach (i; 0 .. 结果.符号数)
    {
        const ulong 基 = cast(ulong)结果.符号表偏移 + cast(ulong)i * 16;
        MachO符号 符号;
        符号.名称偏移 = 读u32(字节, 基 + 0);
        符号.类型 = 字节[cast(size_t)(基 + 4)];
        符号.节号 = 字节[cast(size_t)(基 + 5)];
        符号.描述 = 读u16(字节, 基 + 6);
        符号.值 = 读u64(字节, 基 + 8);
        if (符号.名称偏移 == 0)
            符号.名称 = "";
        else if (符号.名称偏移 >= 结果.字符串表大小)
            throw new Exception("格式校验器：Mach-O 符号名称偏移越界。");
        else
            符号.名称 = 读取字符串(字节, 结果.字符串表偏移 + 符号.名称偏移,
                结果.字符串表偏移 + 结果.字符串表大小, "Mach-O 符号名");
        结果.符号表 ~= 符号;
    }
    return 结果;
}
