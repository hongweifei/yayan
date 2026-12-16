module 后端.格式.二进制;

import 后端.映像.映像材料;

/// 小端字节缓冲区。所有格式头与普通字段均为小端；签名结构使用显式大端写入函数。
struct 字节缓冲
{
    ubyte[] 数据;

    void 追加(const(ubyte)[] 片段)
    {
        数据 ~= 片段;
    }

    void 写u8(ubyte 值)
    {
        数据 ~= 值;
    }

    void 写u16(ushort 值)
    {
        数据 ~= cast(ubyte)(值 & 0xFF);
        数据 ~= cast(ubyte)((值 >> 8) & 0xFF);
    }

    void 写u32(uint 值)
    {
        数据 ~= cast(ubyte)(值 & 0xFF);
        数据 ~= cast(ubyte)((值 >> 8) & 0xFF);
        数据 ~= cast(ubyte)((值 >> 16) & 0xFF);
        数据 ~= cast(ubyte)((值 >> 24) & 0xFF);
    }

    void 写u64(ulong 值)
    {
        foreach (i; 0 .. 8)
            数据 ~= cast(ubyte)((值 >> (8 * i)) & 0xFF);
    }

    void 写u16大端(ushort 值)
    {
        数据 ~= cast(ubyte)((值 >> 8) & 0xFF);
        数据 ~= cast(ubyte)(值 & 0xFF);
    }

    void 写u32大端(uint 值)
    {
        foreach (i; 0 .. 4)
            数据 ~= cast(ubyte)((值 >> (8 * (3 - i))) & 0xFF);
    }

    void 写u64大端(ulong 值)
    {
        foreach (i; 0 .. 8)
            数据 ~= cast(ubyte)((值 >> (8 * (7 - i))) & 0xFF);
    }

    void 写零(ulong 个数)
    {
        if (个数 > cast(ulong)size_t.max)
            throw new Exception("字节缓冲：零填充长度过大。");
        const 旧长 = 数据.length;
        const 新长 = 旧长 + cast(size_t)个数;
        if (新长 < 旧长)
            throw new Exception("字节缓冲：长度溢出。");
        数据.length = 新长;
        数据[旧长 .. 新长] = 0;
    }

    void 补零到(ulong 目标长度)
    {
        if (目标长度 < 数据.length)
            throw new Exception("字节缓冲：目标长度小于当前长度。");
        if (目标长度 > 数据.length)
            写零(目标长度 - 数据.length);
    }

    void 对齐到(ulong 对齐, ubyte 填充 = 0)
    {
        const 目标 = 对齐向上(数据.length, 对齐);
        if (目标 == 数据.length)
            return;
        if (填充 == 0)
        {
            补零到(目标);
            return;
        }
        while (数据.length < 目标)
            数据 ~= 填充;
    }
}

/// 把 值 向上对齐到 对齐 的倍数；对齐 <= 1 时原样返回。
ulong 对齐向上(ulong 值, ulong 对齐)
{
    if (对齐 <= 1)
        return 值;
    const 余数 = 值 % 对齐;
    if (余数 == 0)
        return 值;
    return 值 + (对齐 - 余数);
}

/// 数据区编排结果。偏移均相对数据区起点。
struct 数据区布局
{
    ubyte[] 字节;
    ulong[] 文本偏移;
    ulong[] 全局偏移;
}

/// 按映像材料契约编排文本对象与全局变量，返回数据区字节与各对象偏移。
数据区布局 构造数据区(const ref 映像材料 材料)
{
    字节缓冲 缓冲;
    ulong[] 文本偏移;
    ulong[] 全局偏移;

    foreach (文本; 材料.文本表)
    {
        缓冲.对齐到(8);
        文本偏移 ~= 缓冲.数据.length;
        const 内容 = cast(const(ubyte)[])文本.内容;
        缓冲.写u64(cast(ulong)内容.length);
        缓冲.追加(内容);
        缓冲.写u8(0);
    }

    foreach (全局; 材料.全局表)
    {
        const 对齐 = 全局.对齐 == 0 ? 1 : 全局.对齐;
        缓冲.对齐到(对齐);
        全局偏移 ~= 缓冲.数据.length;
        缓冲.追加(全局.初始数据);
        缓冲.写零(全局.零填充大小);
    }

    return 数据区布局(缓冲.数据, 文本偏移, 全局偏移);
}

void 检查范围(const(ubyte)[] 字节, ulong 偏移, ulong 长度, string 上下文)
{
    if (偏移 > cast(ulong)字节.length ||
        长度 > cast(ulong)字节.length - 偏移)
        throw new Exception(上下文 ~ "：偏移越界。");
}

void 写u8到(ref ubyte[] 字节, ulong 偏移, ubyte 值, string 上下文)
{
    检查范围(字节, 偏移, 1, 上下文);
    字节[cast(size_t)偏移] = 值;
}

void 写u16到(ref ubyte[] 字节, ulong 偏移, ushort 值, string 上下文)
{
    检查范围(字节, 偏移, 2, 上下文);
    const 起点 = cast(size_t)偏移;
    字节[起点] = cast(ubyte)(值 & 0xFF);
    字节[起点 + 1] = cast(ubyte)((值 >> 8) & 0xFF);
}

void 写u32到(ref ubyte[] 字节, ulong 偏移, uint 值, string 上下文)
{
    检查范围(字节, 偏移, 4, 上下文);
    foreach (i; 0 .. 4)
        字节[cast(size_t)偏移 + i] = cast(ubyte)((值 >> (8 * i)) & 0xFF);
}

void 写u64到(ref ubyte[] 字节, ulong 偏移, ulong 值, string 上下文)
{
    检查范围(字节, 偏移, 8, 上下文);
    foreach (i; 0 .. 8)
        字节[cast(size_t)偏移 + i] = cast(ubyte)((值 >> (8 * i)) & 0xFF);
}

uint 取u32(const(ubyte)[] 字节, ulong 偏移, string 上下文)
{
    检查范围(字节, 偏移, 4, 上下文);
    uint 值;
    foreach (i; 0 .. 4)
        值 |= cast(uint)字节[cast(size_t)偏移 + i] << (8 * i);
    return 值;
}

/// 修正类型对应的字段字节数。
ulong 修正字段大小(修正类型 类型)
{
    final switch (类型)
    {
    case 修正类型.绝对64位地址:
    case 修正类型.导入槽绝对64位:
    case 修正类型.导入槽装载:
        return 8;
    case 修正类型.PC相对32位地址:
    case 修正类型.导入槽相对32位:
        return 4;
    }
}

/// 校验修正类型与目标种类的组合是否合法。
void 检查修正组合(const ref 修正记录 修正)
{
    final switch (修正.类型)
    {
    case 修正类型.导入槽相对32位:
    case 修正类型.导入槽绝对64位:
    case 修正类型.导入槽装载:
        if (修正.目标 != 目标种类.导入槽)
            throw new Exception("修正记录：导入槽相关修正的目标必须为导入槽。");
        break;
    case 修正类型.绝对64位地址:
    case 修正类型.PC相对32位地址:
        break;
    }
}

/// 按修正类型把目标地址回填到指定位置。位置地址 为字段所在的虚拟地址。
void 回填修正字段(ref ubyte[] 字节, ulong 偏移, 修正类型 类型, ulong 位置地址,
    ulong 目标地址, string 上下文)
{
    final switch (类型)
    {
    case 修正类型.绝对64位地址:
    case 修正类型.导入槽绝对64位:
        写u64到(字节, 偏移, 目标地址, 上下文);
        break;
    case 修正类型.PC相对32位地址:
    case 修正类型.导入槽相对32位:
    {
        if (位置地址 > ulong.max - 4)
            throw new Exception(上下文 ~ "：PC 相对字段地址溢出。");
        const long 差值 = cast(long)目标地址 - cast(long)(位置地址 + 4);
        if (差值 < cast(long)int.min || 差值 > cast(long)int.max)
            throw new Exception(上下文 ~ "：PC 相对 32 位位移超出范围。");
        写u32到(字节, 偏移, cast(uint)cast(int)差值, 上下文);
        break;
    }
    case 修正类型.导入槽装载:
    {
        检查范围(字节, 偏移, 8, 上下文);
        uint adrp = 取u32(字节, 偏移, 上下文);
        uint ldr = 取u32(字节, 偏移 + 4, 上下文);
        if ((adrp & 0x9F000000u) != 0x90000000u)
            throw new Exception(上下文 ~ "：AArch64 装载修正首指令不是 ADRP 占位。");
        if ((ldr & 0xFFC00000u) != 0xF9400000u)
            throw new Exception(上下文 ~ "：AArch64 装载修正次指令不是 LDR 64 位无符号偏移占位。");
        const uint 寄存器 = adrp & 0x1Fu;
        if ((ldr & 0x1Fu) != 寄存器 || ((ldr >> 5) & 0x1Fu) != 寄存器)
            throw new Exception(上下文 ~ "：AArch64 装载修正的 LDR 目的寄存器与基址必须等于 ADRP 目的寄存器。");

        if (目标地址 > cast(ulong)long.max || 位置地址 > cast(ulong)long.max)
            throw new Exception(上下文 ~ "：AArch64 装载修正地址超出范围。");
        const long 页差 = cast(long)(目标地址 & ~0xFFFUL) -
            cast(long)(位置地址 & ~0xFFFUL);
        const long 页数 = 页差 >> 12;
        if (页数 < -(1L << 20) || 页数 > (1L << 20) - 1)
            throw new Exception(上下文 ~ "：AArch64 ADRP 页位移超出范围。");
        const uint 低两位 = cast(uint)(页数 & 3);
        const uint 高位 = cast(uint)((页数 >> 2) & 0x7FFFF);
        adrp = (adrp & ~((3u << 29) | (0x7FFFFu << 5))) |
            (低两位 << 29) | (高位 << 5);

        const uint 页内 = cast(uint)(目标地址 & 0xFFFUL);
        ldr = (ldr & ~(0xFFFu << 10)) | (页内 << 10);

        写u32到(字节, 偏移, adrp, 上下文);
        写u32到(字节, 偏移 + 4, ldr, 上下文);
        break;
    }
    }
}
