module 后端.架构.aarch64.编码器;

/// AArch64 固定 32 位指令编码器。所有寄存器编号为 0..31，非法立即数或位移越界时抛出异常。

/// 条件码编码（AArch64 cond 字段）。
enum 条件码 : uint
{
    相等 = 0,
    不相等 = 1,
    进位 = 2,
    未进位 = 3,
    负数 = 4,
    正数 = 5,
    溢出 = 6,
    未溢出 = 7,
    高于 = 8,
    低于或等于 = 9,
    大于等于 = 10,
    小于 = 11,
    大于 = 12,
    小于等于 = 13,
    总是 = 14,
}

/// 零寄存器与栈指针的寄存器编号。
enum uint 零寄存器 = 31;
enum uint 栈指针 = 31;

/// 反转条件码低位；用于把“成立”条件取反。
条件码 反转条件(条件码 值)
{
    return cast(条件码)(cast(uint)值 ^ 1);
}

/// 把比较谓词（0 等于、1 不等于、2 小于、3 小于等于、4 大于、5 大于等于）
/// 转换为条件码。无符号为真时使用无符号条件。
条件码 比较条件(uint 谓词, bool 无符号)
{
    switch (cast(ubyte)谓词)
    {
    case 0: return 条件码.相等;
    case 1: return 条件码.不相等;
    case 2: return 无符号 ? 条件码.未进位 : 条件码.小于;
    case 3: return 无符号 ? 条件码.低于或等于 : 条件码.小于等于;
    case 4: return 无符号 ? 条件码.高于 : 条件码.大于;
    case 5: return 无符号 ? 条件码.进位 : 条件码.大于等于;
    default: return 条件码.相等;
    }
}

private void 检查寄存器(uint 编号)
{
    if (编号 > 31)
        throw new Exception("AArch64 编码器：寄存器编号超出 0..31。");
}

private uint 编码偏移字段(uint 基址, uint 基址位偏移, long 偏移, uint 单位大小, uint 位数,
    string 名称)
{
    if (偏移 < 0)
        throw new Exception("AArch64 编码器：" ~ 名称 ~ " 不能为负。");
    const ulong 无符号偏移 = cast(ulong)偏移;
    if (无符号偏移 % 单位大小 != 0)
        throw new Exception("AArch64 编码器：" ~ 名称 ~ " 未按访问宽度对齐。");
    const ulong 单位数 = 无符号偏移 / 单位大小;
    const ulong 上限 = (1UL << 位数) - 1;
    if (单位数 > 上限)
        throw new Exception("AArch64 编码器：" ~ 名称 ~ " 超出立即数字段范围。");
    return cast(uint)单位数 << 基址位偏移;
}

/// MOVZ Xd, #立即数, LSL #移位。移位必须是 0、16、32 或 48。
uint 移动零(uint 目标寄存器, ushort 立即数, uint 左移位数 = 0)
{
    检查寄存器(目标寄存器);
    if (左移位数 > 48 || (左移位数 & 15) != 0)
        throw new Exception("AArch64 编码器：MOVZ 移位必须是 0、16、32 或 48。");
    const uint 半字 = 左移位数 / 16;
    return 0xD2800000u | (半字 << 21) | (cast(uint)立即数 << 5) | 目标寄存器;
}

/// MOVK Xd, #立即数, LSL #移位。
uint 移动保留(uint 目标寄存器, ushort 立即数, uint 左移位数 = 0)
{
    检查寄存器(目标寄存器);
    if (左移位数 > 48 || (左移位数 & 15) != 0)
        throw new Exception("AArch64 编码器：MOVK 移位必须是 0、16、32 或 48。");
    const uint 半字 = 左移位数 / 16;
    return 0xF2800000u | (半字 << 21) | (cast(uint)立即数 << 5) | 目标寄存器;
}

/// MOVN Xd, #立即数, LSL #移位。
uint 移动非(uint 目标寄存器, ushort 立即数, uint 左移位数 = 0)
{
    检查寄存器(目标寄存器);
    if (左移位数 > 48 || (左移位数 & 15) != 0)
        throw new Exception("AArch64 编码器：MOVN 移位必须是 0、16、32 或 48。");
    const uint 半字 = 左移位数 / 16;
    return 0x92800000u | (半字 << 21) | (cast(uint)立即数 << 5) | 目标寄存器;
}

/// 寄存器数据移动：MOV Xd, Xm。
uint 数据移动(uint 目标寄存器, uint 来源寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    return 0xAA0003E0u | (来源寄存器 << 16) | 目标寄存器;
}

/// 寄存器加法：ADD Xd, Xn, Xm。
uint 加法寄存器(uint 目标寄存器, uint 左寄存器, uint 右寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    return 0x8B000000u | (右寄存器 << 16) | (左寄存器 << 5) | 目标寄存器;
}

/// 寄存器减法：SUB Xd, Xn, Xm。
uint 减法寄存器(uint 目标寄存器, uint 左寄存器, uint 右寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    return 0xCB000000u | (右寄存器 << 16) | (左寄存器 << 5) | 目标寄存器;
}

/// 加法立即数：ADD Xd, Xn, #立即数(, LSL #12)。
uint 加法立即数(uint 目标寄存器, uint 来源寄存器, ushort 立即数, bool 左移十二位 = false)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    if (立即数 > 4095)
        throw new Exception("AArch64 编码器：ADD 立即数超出 12 位。");
    return 0x91000000u | (左移十二位 ? (1u << 22) : 0) |
        (cast(uint)立即数 << 10) | (来源寄存器 << 5) | 目标寄存器;
}

/// 减法立即数：SUB Xd, Xn, #立即数(, LSL #12)。
uint 减法立即数(uint 目标寄存器, uint 来源寄存器, ushort 立即数, bool 左移十二位 = false)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    if (立即数 > 4095)
        throw new Exception("AArch64 编码器：SUB 立即数超出 12 位。");
    return 0xD1000000u | (左移十二位 ? (1u << 22) : 0) |
        (cast(uint)立即数 << 10) | (来源寄存器 << 5) | 目标寄存器;
}

/// 带移位的寄存器加法：移位类型 0=LSL、1=LSR、2=ASR、3=ROR。
uint 移位加寄存器(uint 目标寄存器, uint 左寄存器, uint 右寄存器,
    uint 移位类型, uint 移位位数)
{
    检查寄存器(目标寄存器);
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    if (移位类型 > 3 || 移位位数 > 63)
        throw new Exception("AArch64 编码器：移位参数超出范围。");
    return 0x8B000000u | (移位类型 << 22) | (右寄存器 << 16) |
        (移位位数 << 10) | (左寄存器 << 5) | 目标寄存器;
}

/// 带移位的寄存器减法。
uint 移位减寄存器(uint 目标寄存器, uint 左寄存器, uint 右寄存器,
    uint 移位类型, uint 移位位数)
{
    检查寄存器(目标寄存器);
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    if (移位类型 > 3 || 移位位数 > 63)
        throw new Exception("AArch64 编码器：移位参数超出范围。");
    return 0xCB000000u | (移位类型 << 22) | (右寄存器 << 16) |
        (移位位数 << 10) | (左寄存器 << 5) | 目标寄存器;
}

/// MADD：Xd = Xn * Xm + Xa。
uint 乘加(uint 目标寄存器, uint 乘寄存器一, uint 乘寄存器二, uint 加数寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(乘寄存器一);
    检查寄存器(乘寄存器二);
    检查寄存器(加数寄存器);
    return 0x9B000000u | (乘寄存器二 << 16) | (加数寄存器 << 10) |
        (乘寄存器一 << 5) | 目标寄存器;
}

/// MSUB：Xd = Xa - Xn * Xm。
uint 乘减(uint 目标寄存器, uint 乘寄存器一, uint 乘寄存器二, uint 减数寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(乘寄存器一);
    检查寄存器(乘寄存器二);
    检查寄存器(减数寄存器);
    return 0x9B008000u | (乘寄存器二 << 16) | (减数寄存器 << 10) |
        (乘寄存器一 << 5) | 目标寄存器;
}

/// MUL：Xd = Xn * Xm。
uint 相乘(uint 目标寄存器, uint 左寄存器, uint 右寄存器)
{
    return 乘加(目标寄存器, 左寄存器, 右寄存器, 零寄存器);
}

/// SDIV/UDIV。无符号为真时使用 UDIV。
uint 除法(bool 无符号, uint 目标寄存器, uint 被除数寄存器, uint 除数寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(被除数寄存器);
    检查寄存器(除数寄存器);
    return (无符号 ? 0x9AC00800u : 0x9AC00C00u) |
        (除数寄存器 << 16) | (被除数寄存器 << 5) | 目标寄存器;
}

/// 按位与：AND Xd, Xn, Xm。
uint 按位与(uint 目标寄存器, uint 左寄存器, uint 右寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    return 0x8A000000u | (右寄存器 << 16) | (左寄存器 << 5) | 目标寄存器;
}

/// 按位或：ORR Xd, Xn, Xm。
uint 按位或(uint 目标寄存器, uint 左寄存器, uint 右寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    return 0xAA000000u | (右寄存器 << 16) | (左寄存器 << 5) | 目标寄存器;
}

/// 按位异或：EOR Xd, Xn, Xm。
uint 按位异或(uint 目标寄存器, uint 左寄存器, uint 右寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    return 0xCA000000u | (右寄存器 << 16) | (左寄存器 << 5) | 目标寄存器;
}

/// 按位清除：BIC Xd, Xn, Xm。
uint 按位清除(uint 目标寄存器, uint 左寄存器, uint 右寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    return 0x8A200000u | (右寄存器 << 16) | (左寄存器 << 5) | 目标寄存器;
}

/// 按位取反：MVN Xd, Xm。
uint 取反(uint 目标寄存器, uint 来源寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    return 0xAA2003E0u | (来源寄存器 << 16) | 目标寄存器;
}

/// 左移可变：LSLV Xd, Xn, Xm。
uint 左移可变(uint 目标寄存器, uint 来源寄存器, uint 移位寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    检查寄存器(移位寄存器);
    return 0x9AC02000u | (移位寄存器 << 16) | (来源寄存器 << 5) | 目标寄存器;
}

/// 右移可变：算术为真用 ASRV，否则用 LSRV。
uint 右移可变(bool 算术, uint 目标寄存器, uint 来源寄存器, uint 移位寄存器)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    检查寄存器(移位寄存器);
    return (算术 ? 0x9AC02800u : 0x9AC02400u) |
        (移位寄存器 << 16) | (来源寄存器 << 5) | 目标寄存器;
}

/// 左移立即数：LSL Xd, Xn, #位数。
uint 左移立即数(uint 目标寄存器, uint 来源寄存器, uint 位数)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    if (位数 > 63)
        throw new Exception("AArch64 编码器：移位位数超出范围。");
    const uint 反移位 = (64 - 位数) & 63;
    return 0xD3400000u | (反移位 << 16) | ((63 - 位数) << 10) |
        (来源寄存器 << 5) | 目标寄存器;
}

/// 右移立即数：算术为真用 ASR，否则用 LSR。
uint 右移立即数(bool 算术, uint 目标寄存器, uint 来源寄存器, uint 位数)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    if (位数 > 63)
        throw new Exception("AArch64 编码器：移位位数超出范围。");
    const uint 基码 = 算术 ? 0x93400000u : 0xD3400000u;
    return 基码 | (位数 << 16) | (63u << 10) | (来源寄存器 << 5) | 目标寄存器;
}

/// 位段提取：UBFX Xd, Xn, #起始位, #宽度。
uint 位段提取(uint 目标寄存器, uint 来源寄存器, uint 起始位, uint 宽度)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    if (宽度 == 0 || 起始位 >= 64 || 起始位 + 宽度 > 64)
        throw new Exception("AArch64 编码器：位段提取范围非法。");
    return 0xD3400000u | (起始位 << 16) | ((起始位 + 宽度 - 1) << 10) |
        (来源寄存器 << 5) | 目标寄存器;
}

/// 符号扩展到 64 位：SXTB/SXTH/SXTW/MOV。
uint 符号扩展到64(uint 目标寄存器, uint 来源寄存器, uint 宽度字节)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    switch (宽度字节)
    {
    case 1: return 0x93401C00u | (来源寄存器 << 5) | 目标寄存器;
    case 2: return 0x93403C00u | (来源寄存器 << 5) | 目标寄存器;
    case 4: return 0x93407C00u | (来源寄存器 << 5) | 目标寄存器;
    case 8: return 数据移动(目标寄存器, 来源寄存器);
    default: throw new Exception("AArch64 编码器：扩展宽度必须是 1、2、4 或 8。");
    }
}

/// 零扩展到 64 位：UXTB/UXTH/UBFX(32)/MOV，结果高位清零。
uint 零扩展到64(uint 目标寄存器, uint 来源寄存器, uint 宽度字节)
{
    检查寄存器(目标寄存器);
    检查寄存器(来源寄存器);
    switch (宽度字节)
    {
    case 1: return 0x53001C00u | (来源寄存器 << 5) | 目标寄存器;
    case 2: return 0x53003C00u | (来源寄存器 << 5) | 目标寄存器;
    case 4: return 位段提取(目标寄存器, 来源寄存器, 0, 32);
    case 8: return 数据移动(目标寄存器, 来源寄存器);
    default: throw new Exception("AArch64 编码器：截断宽度必须是 1、2、4 或 8。");
    }
}

/// 截断到指定宽度字节：保留低位、高位清零。
uint 截断到宽度(uint 目标寄存器, uint 来源寄存器, uint 宽度字节)
{
    return 零扩展到64(目标寄存器, 来源寄存器, 宽度字节);
}

/// 比较：CMP Xn, Xm。
uint 比较(uint 左寄存器, uint 右寄存器)
{
    检查寄存器(左寄存器);
    检查寄存器(右寄存器);
    return 0xEB000000u | (右寄存器 << 16) | (左寄存器 << 5) | 零寄存器;
}

/// 比较立即数：CMP Xn, #立即数。
uint 比较立即数(uint 寄存器, ushort 立即数)
{
    检查寄存器(寄存器);
    if (立即数 > 4095)
        throw new Exception("AArch64 编码器：CMP 立即数超出 12 位。");
    return 0xF100001Fu | (cast(uint)立即数 << 10) | (寄存器 << 5);
}

/// 条件置位：CSET Xd, 条件码。
uint 条件置位(uint 目标寄存器, 条件码 条件)
{
    检查寄存器(目标寄存器);
    const uint 取反 = cast(uint)反转条件(条件);
    return 0x9A9F0400u | (31u << 16) | (取反 << 12) | (31u << 5) | 目标寄存器;
}

/// 条件选择：CSEL Xd, 真值寄存器, 假值寄存器, 条件码。
uint 条件选择(uint 目标寄存器, uint 真值寄存器, uint 假值寄存器, 条件码 条件)
{
    检查寄存器(目标寄存器);
    检查寄存器(真值寄存器);
    检查寄存器(假值寄存器);
    return 0x9A800000u | (假值寄存器 << 16) | (cast(uint)条件 << 12) |
        (真值寄存器 << 5) | 目标寄存器;
}

/// 无条件分支 B。相对字节偏移须为 4 的倍数且在 ±128MB 内。
uint 分支(long 相对字节偏移)
{
     if ((相对字节偏移 & 3) != 0)
        throw new Exception("AArch64 编码器：分支位移未按 4 字节对齐。");
    const long 字偏移 = 相对字节偏移 >> 2;
    if (字偏移 < -(1L << 25) || 字偏移 > (1L << 25) - 1)
        throw new Exception("AArch64 编码器：分支位移超出范围。");
    return 0x14000000u | (cast(uint)cast(long)字偏移 & 0x03FFFFFFu);
}

/// 分支链接 BL。
uint 分支链接(long 相对字节偏移)
{
    if ((相对字节偏移 & 3) != 0)
        throw new Exception("AArch64 编码器：分支位移未按 4 字节对齐。");
    const long 字偏移 = 相对字节偏移 >> 2;
    if (字偏移 < -(1L << 25) || 字偏移 > (1L << 25) - 1)
        throw new Exception("AArch64 编码器：链接分支位移超出范围。");
    return 0x94000000u | (cast(uint)cast(long)字偏移 & 0x03FFFFFFu);
}

/// 条件分支 B.cond。相对字节偏移范围 ±1MB。
uint 条件分支(条件码 条件, long 相对字节偏移)
{
    if ((相对字节偏移 & 3) != 0)
        throw new Exception("AArch64 编码器：条件分支位移未按 4 字节对齐。");
    const long 字偏移 = 相对字节偏移 >> 2;
    if (字偏移 < -(1L << 18) || 字偏移 > (1L << 18) - 1)
        throw new Exception("AArch64 编码器：条件分支位移超出范围。");
    return 0x54000000u | (cast(uint)cast(long)字偏移 << 5) | (cast(uint)条件 & 15);
}

/// CBZ/CBNZ 64 位寄存器。非零为真时使用 CBNZ，否则 CBZ。
uint 零测试分支(uint 寄存器, long 相对字节偏移, bool 非零 = false)
{
    检查寄存器(寄存器);
    if ((相对字节偏移 & 3) != 0)
        throw new Exception("AArch64 编码器：条件分支位移未按 4 字节对齐。");
    const long 字偏移 = 相对字节偏移 >> 2;
    if (字偏移 < -(1L << 18) || 字偏移 > (1L << 18) - 1)
        throw new Exception("AArch64 编码器：零测试分支位移超出范围。");
    return (非零 ? 0xB5000000u : 0xB4000000u) |
        (cast(uint)cast(long)字偏移 << 5) | 寄存器;
}

/// 寄存器分支 BR Xn。
uint 寄存器分支(uint 寄存器)
{
    检查寄存器(寄存器);
    return 0xD61F0000u | (寄存器 << 5);
}

/// 寄存器调用 BLR Xn。
uint 寄存器调用(uint 寄存器)
{
    检查寄存器(寄存器);
    return 0xD63F0000u | (寄存器 << 5);
}

/// 加载 64 位字面量：LDR Xt, literal。相对字节偏移为字面量相对当前指令的位移。
uint 字面量加载64(uint 目标寄存器, long 相对字节偏移)
{
    检查寄存器(目标寄存器);
    if ((相对字节偏移 & 3) != 0)
        throw new Exception("AArch64 编码器：字面量位移未按 4 字节对齐。");
    const long 字偏移 = 相对字节偏移 >> 2;
    if (字偏移 < -(1L << 18) || 字偏移 > (1L << 18) - 1)
        throw new Exception("AArch64 编码器：字面量加载位移超出范围。");
    return 0x58000000u | (cast(uint)cast(long)字偏移 << 5) | 目标寄存器;
}

/// 加载双精度字面量：LDR Dt, literal。
uint 字面量加载双精度(uint 目标寄存器, long 相对字节偏移)
{
    检查寄存器(目标寄存器);
    if ((相对字节偏移 & 3) != 0)
        throw new Exception("AArch64 编码器：字面量位移未按 4 字节对齐。");
    const long 字偏移 = 相对字节偏移 >> 2;
    if (字偏移 < -(1L << 18) || 字偏移 > (1L << 18) - 1)
        throw new Exception("AArch64 编码器：双精度字面量加载位移超出范围。");
    return 0x5C000000u | (cast(uint)cast(long)字偏移 << 5) | 目标寄存器;
}

/// ADRP 指令编码。页差为目标页号减指令所在页号，范围 ±2^20 页。
uint 页相对地址(uint 目标寄存器, long 页差)
{
    检查寄存器(目标寄存器);
    if (页差 < -(1L << 20) || 页差 > (1L << 20) - 1)
        throw new Exception("AArch64 编码器：ADRP 页位移超出范围。");
    const uint 原码 = cast(uint)页差;
    const uint 低位 = 原码 & 3;
    const uint 高位 = (原码 >> 2) & 0x7FFFF;
    return 0x90000000u | (低位 << 29) | (高位 << 5) | 目标寄存器;
}

/// 根据指令地址与目标地址生成 ADRP 编码。
uint 页相对地址(uint 目标寄存器, ulong 指令地址, ulong 目标地址)
{
    if (指令地址 > cast(ulong)long.max || 目标地址 > cast(ulong)long.max)
        throw new Exception("AArch64 编码器：ADRP 地址超出范围。");
    const long 页差 = (cast(long)(目标地址 & ~0xFFFUL) -
        cast(long)(指令地址 & ~0xFFFUL)) >> 12;
    return 页相对地址(目标寄存器, 页差);
}

/// 导入槽装载修正的首指令：ADRP Xd, #0。
uint 导入槽装载首(uint 寄存器)
{
    检查寄存器(寄存器);
    return 0x90000000u | 寄存器;
}

/// 导入槽装载修正的次指令：LDR Xd, [Xd, #0]。
uint 导入槽装载次(uint 寄存器)
{
    检查寄存器(寄存器);
    return 0xF9400000u | (寄存器 << 5) | 寄存器;
}

/// 系统调用：SVC #0。
uint 系统调用()
{
    return 0xD4000001u;
}

/// 内存屏障：DMB ISH。
uint 内存屏障()
{
    return 0xD5033BBFu;
}

/// 返回：RET。
uint 返回()
{
    return 0xD65F03C0u;
}

/// 空操作：NOP。
uint 空操作()
{
    return 0xD503201Fu;
}

private uint 加载存储编码(uint 基码, uint 目标寄存器, uint 基址寄存器, long 偏移,
    uint 单位大小, string 名称)
{
    检查寄存器(目标寄存器);
    检查寄存器(基址寄存器);
    return 基码 | 编码偏移字段(0, 10, 偏移, 单位大小, 12, 名称) |
        (基址寄存器 << 5) | 目标寄存器;
}

/// 64 位加载：LDR Xt, [Xn, #偏移]。
uint 加载字(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0xF9400000u, 目标寄存器, 基址寄存器, 偏移, 8, "64 位加载偏移");
}

/// 64 位存储：STR Xt, [Xn, #偏移]。
uint 存储字(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0xF9000000u, 目标寄存器, 基址寄存器, 偏移, 8, "64 位存储偏移");
}

/// 32 位加载并零扩展到 64 位：LDR Wt, [Xn, #偏移]。
uint 加载双字(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0xB9400000u, 目标寄存器, 基址寄存器, 偏移, 4, "32 位加载偏移");
}

/// 32 位存储：STR Wt, [Xn, #偏移]。
uint 存储双字(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0xB9000000u, 目标寄存器, 基址寄存器, 偏移, 4, "32 位存储偏移");
}

/// 字节加载零扩展：LDRB Wt, [Xn, #偏移]。
uint 加载字节零扩展(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0x39400000u, 目标寄存器, 基址寄存器, 偏移, 1, "字节加载偏移");
}

/// 字节加载符号扩展：LDRSB Xt, [Xn, #偏移]。
uint 加载字节符号扩展(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0x39800000u, 目标寄存器, 基址寄存器, 偏移, 1, "字节符号加载偏移");
}

/// 字节存储：STRB Wt, [Xn, #偏移]。
uint 存储字节(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0x39000000u, 目标寄存器, 基址寄存器, 偏移, 1, "字节存储偏移");
}

/// 半字加载零扩展：LDRH Wt, [Xn, #偏移]。
uint 加载半字零扩展(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0x79400000u, 目标寄存器, 基址寄存器, 偏移, 2, "半字加载偏移");
}

/// 半字加载符号扩展：LDRSH Xt, [Xn, #偏移]。
uint 加载半字符号扩展(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0x79800000u, 目标寄存器, 基址寄存器, 偏移, 2, "半字符号加载偏移");
}

/// 半字存储：STRH Wt, [Xn, #偏移]。
uint 存储半字(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0x79000000u, 目标寄存器, 基址寄存器, 偏移, 2, "半字存储偏移");
}

/// 32 位符号加载：LDRSW Xt, [Xn, #偏移]。
uint 加载双字符号扩展(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0xB9800000u, 目标寄存器, 基址寄存器, 偏移, 4, "32 位符号加载偏移");
}

/// 双精度加载：LDR Dt, [Xn, #偏移]。
uint 加载双精度(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0xFD400000u, 目标寄存器, 基址寄存器, 偏移, 8, "双精度加载偏移");
}

/// 双精度存储：STR Dt, [Xn, #偏移]。
uint 存储双精度(uint 目标寄存器, uint 基址寄存器, long 偏移 = 0)
{
    return 加载存储编码(0xFD000000u, 目标寄存器, 基址寄存器, 偏移, 8, "双精度存储偏移");
}

/// 成对存储：STP Xt1, Xt2, [Xn, #偏移]。偏移须为 8 的倍数且在 -512..504 内。
uint 成对存储(uint 寄存器一, uint 寄存器二, uint 基址寄存器, long 偏移 = 0)
{
    检查寄存器(寄存器一);
    检查寄存器(寄存器二);
    检查寄存器(基址寄存器);
    if (偏移 < -512 || 偏移 > 504 || (偏移 & 7) != 0)
        throw new Exception("AArch64 编码器：成对存储偏移非法。");
    const uint 立即数 = cast(uint)((偏移 >> 3) & 0x7F);
    return 0xA9000000u | (立即数 << 15) | (寄存器二 << 10) |
        (基址寄存器 << 5) | 寄存器一;
}

/// 成对加载：LDP Xt1, Xt2, [Xn, #偏移]。
uint 成对加载(uint 寄存器一, uint 寄存器二, uint 基址寄存器, long 偏移 = 0)
{
    检查寄存器(寄存器一);
    检查寄存器(寄存器二);
    检查寄存器(基址寄存器);
    if (偏移 < -512 || 偏移 > 504 || (偏移 & 7) != 0)
        throw new Exception("AArch64 编码器：成对加载偏移非法。");
    const uint 立即数 = cast(uint)((偏移 >> 3) & 0x7F);
    return 0xA9400000u | (立即数 << 15) | (寄存器二 << 10) |
        (基址寄存器 << 5) | 寄存器一;
}

/// 整数转双精度：SCVTF/UCVTF Dd, Xn/Wn。来源三十二位为真时按 32 位来源转换。
uint 整数转双精度(uint 浮点目标, uint 通用来源, bool 无符号, bool 来源三十二位 = false)
{
    检查寄存器(浮点目标);
    检查寄存器(通用来源);
    const uint 基码 = 来源三十二位 ? 0x1E620000u : 0x9E620000u;
    return 基码 | (无符号 ? 0x10000u : 0u) | (通用来源 << 5) | 浮点目标;
}

/// 双精度转整数：FCVTZS/FCVTZU Xd/Wd, Dn。目标三十二位为真时写入 32 位目标。
uint 双精度转整数(uint 通用目标, uint 浮点来源, bool 无符号, bool 目标三十二位 = false)
{
    检查寄存器(通用目标);
    检查寄存器(浮点来源);
    const uint 基码 = 目标三十二位 ? 0x1E780000u : 0x9E780000u;
    return 基码 | (无符号 ? 0x10000u : 0u) | (浮点来源 << 5) | 通用目标;
}

/// 双精度加法：FADD Dd, Dn, Dm。
uint 双精度加(uint 目标, uint 左, uint 右)
{
    检查寄存器(目标);
    检查寄存器(左);
    检查寄存器(右);
    return 0x1E602800u | (右 << 16) | (左 << 5) | 目标;
}

/// 双精度减法：FSUB。
uint 双精度减(uint 目标, uint 左, uint 右)
{
    检查寄存器(目标);
    检查寄存器(左);
    检查寄存器(右);
    return 0x1E603800u | (右 << 16) | (左 << 5) | 目标;
}

/// 双精度乘法：FMUL。
uint 双精度乘(uint 目标, uint 左, uint 右)
{
    检查寄存器(目标);
    检查寄存器(左);
    检查寄存器(右);
    return 0x1E600800u | (右 << 16) | (左 << 5) | 目标;
}

/// 双精度除法：FDIV。
uint 双精度除(uint 目标, uint 左, uint 右)
{
    检查寄存器(目标);
    检查寄存器(左);
    检查寄存器(右);
    return 0x1E601800u | (右 << 16) | (左 << 5) | 目标;
}

/// 双精度融合乘加：FMADD Dd, Dn, Dm, Da（Dd = Da + Dn * Dm，单次舍入）。
uint 双精度乘加(uint 目标, uint 乘左, uint 乘右, uint 加数)
{
    检查寄存器(目标);
    检查寄存器(乘左);
    检查寄存器(乘右);
    检查寄存器(加数);
    return 0x1F400000u | (乘右 << 16) | (加数 << 10) | (乘左 << 5) | 目标;
}

/// 双精度融合乘减：FMSUB Dd, Dn, Dm, Da（Dd = Da - Dn * Dm）。
uint 双精度乘减(uint 目标, uint 乘左, uint 乘右, uint 减数)
{
    检查寄存器(目标);
    检查寄存器(乘左);
    检查寄存器(乘右);
    检查寄存器(减数);
    return 0x1F408000u | (乘右 << 16) | (减数 << 10) | (乘左 << 5) | 目标;
}

/// 双精度取负：FNEG Dd, Dn。
uint 双精度负(uint 目标, uint 来源)
{
    检查寄存器(目标);
    检查寄存器(来源);
    return 0x1E614000u | (来源 << 5) | 目标;
}

/// 双精度绝对值：FABS Dd, Dn。
uint 双精度绝对(uint 目标, uint 来源)
{
    检查寄存器(目标);
    检查寄存器(来源);
    return 0x1E60C000u | (来源 << 5) | 目标;
}

/// 双精度平方根：FSQRT Dd, Dn。
uint 双精度平方根(uint 目标, uint 来源)
{
    检查寄存器(目标);
    检查寄存器(来源);
    return 0x1E61C000u | (来源 << 5) | 目标;
}

/// 双精度比较：FCMP Dn, Dm。
uint 双精度比较(uint 左, uint 右)
{
    检查寄存器(左);
    检查寄存器(右);
    return 0x1E602000u | (右 << 16) | (左 << 5);
}

/// 双精度与零比较：FCMP Dn, #0.0。
uint 双精度比较零(uint 寄存器)
{
    检查寄存器(寄存器);
    return 0x1E602000u | (寄存器 << 5) | 8u;
}

/// 双精度向零截断转整数后按就近偶数取整：FCVTNS/FCVTNU Xd/Wd, Dn。
uint 双精度转整数近(uint 通用目标, uint 浮点来源, bool 无符号 = false,
    bool 目标三十二位 = false)
{
    检查寄存器(通用目标);
    检查寄存器(浮点来源);
    const uint 基码 = 目标三十二位 ? 0x1E600000u : 0x9E600000u;
    return 基码 | (无符号 ? 0x10000u : 0u) | (浮点来源 << 5) | 通用目标;
}

/// 双精度四舍五入到最近整数：FRINTN Dd, Dn。
uint 双精度取整近(uint 目标, uint 来源)
{
    检查寄存器(目标);
    检查寄存器(来源);
    return 0x1E644000u | (来源 << 5) | 目标;
}

/// 双精度向零取整：FRINTZ Dd, Dn。
uint 双精度取整零(uint 目标, uint 来源)
{
    检查寄存器(目标);
    检查寄存器(来源);
    return 0x1E65C000u | (来源 << 5) | 目标;
}

/// 通用寄存器位模式移入双精度寄存器：FMOV Dd, Xn。
uint 通用移动至双精度(uint 浮点目标, uint 通用来源)
{
    检查寄存器(浮点目标);
    检查寄存器(通用来源);
    return 0x9E670000u | (通用来源 << 5) | 浮点目标;
}

/// 双精度寄存器位模式移入通用寄存器：FMOV Xd, Dn。
uint 双精度移动至通用(uint 通用目标, uint 浮点来源)
{
    检查寄存器(通用目标);
    检查寄存器(浮点来源);
    return 0x9E660000u | (浮点来源 << 5) | 通用目标;
}
