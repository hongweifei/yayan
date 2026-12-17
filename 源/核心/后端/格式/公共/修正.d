module 后端.格式.公共.修正;

import 后端.接口.映像材料;
import 后端.格式.公共.字节缓冲;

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
        const long 差值 = cast(long)(目标地址 - (位置地址 + 4));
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

        const ulong 目标页 = 目标地址 & ~0xFFFUL;
        const ulong 位置页 = 位置地址 & ~0xFFFUL;
        const long 页差 = cast(long)(目标页 - 位置页);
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

/// 各格式计算出的修正目标地址表。各格式只填自己的地址与错误消息，公共层统一解析并回填。
struct 修正地址表
{
    string 格式名;
    string 外部导入越界消息;
    string 导入槽越界消息;
    ulong[] 函数地址;
    ulong[] 文本地址;
    ulong[] 全局地址;
    ulong[] 外部导入地址;
    ulong[] 导入槽地址;
}

private ulong 取修正地址(const(ulong)[] 地址表, ulong 索引, string 格式名,
    string 自定义越界消息, string 表名)
{
    if (索引 >= 地址表.length)
        throw new Exception(自定义越界消息.length > 0 ? 自定义越界消息 :
            格式名 ~ " 写出器：" ~ 表名 ~ "索引越界。");
    return 地址表[cast(size_t)索引];
}

/// 按修正记录的目标种类与索引从地址表解析最终目标地址。
ulong 解析修正目标(const ref 修正记录 修正, const ref 修正地址表 地址表)
{
    final switch (修正.目标)
    {
    case 目标种类.函数:
        return 取修正地址(地址表.函数地址, 修正.索引, 地址表.格式名, "", "函数表");
    case 目标种类.文本:
        return 取修正地址(地址表.文本地址, 修正.索引, 地址表.格式名, "", "文本表");
    case 目标种类.全局:
        return 取修正地址(地址表.全局地址, 修正.索引, 地址表.格式名, "", "全局表");
    case 目标种类.外部导入:
        return 取修正地址(地址表.外部导入地址, 修正.索引, 地址表.格式名,
            地址表.外部导入越界消息, "导入表");
    case 目标种类.导入槽:
        return 取修正地址(地址表.导入槽地址, 修正.索引, 地址表.格式名,
            地址表.导入槽越界消息, "导入表");
    }
}

/// 对代码区与数据区统一应用修正表：校验组合、解析目标、校验字段范围并回填。
void 应用修正表(const(修正记录)[] 修正表, ref ubyte[] 代码字节, ulong 代码虚拟基址,
    ref ubyte[] 数据字节, ulong 数据虚拟基址, const ref 修正地址表 地址表)
{
    foreach (修正; 修正表)
    {
        检查修正组合(修正);
        const 字段长 = 修正字段大小(修正.类型);
        const 目标 = 解析修正目标(修正, 地址表);
        if (修正.区域 == 所在区域.代码)
        {
            const 上下文 = 地址表.格式名 ~ " 代码修正";
            检查范围(代码字节, 修正.偏移, 字段长, 上下文);
            回填修正字段(代码字节, 修正.偏移, 修正.类型,
                代码虚拟基址 + 修正.偏移, 目标 + cast(ulong)修正.加数, 上下文);
        }
        else
        {
            const 上下文 = 地址表.格式名 ~ " 数据修正";
            检查范围(数据字节, 修正.偏移, 字段长, 上下文);
            回填修正字段(数据字节, 修正.偏移, 修正.类型,
                数据虚拟基址 + 修正.偏移, 目标 + cast(ulong)修正.加数, 上下文);
        }
    }
}
