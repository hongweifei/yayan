module 测试.套件.映像格式实现.ELF公共;

import 测试.格式校验;
import 后端.接口.映像材料;
import 后端.格式.ELF : 写出ELF;
import 测试.套件.映像格式实现.夹具;

bool 找ELF段(const ref ELF检查结果 结果, bool 可执行, out ELF程序头 目标)
{
    foreach (p; 结果.程序头表)
    {
        if (p.类型 != ELF程序头类型.PT_LOAD)
            continue;
        const bool 执行 = (p.权限 & ELF权限.可执行) != 0;
        if (执行 == 可执行)
        {
            目标 = p;
            return true;
        }
    }
    return false;
}

bool 映射ELF偏移(const ref ELF检查结果 结果, ulong 虚拟地址, ulong 长度,
    out ulong 文件偏移)
{
    文件偏移 = 0;
    foreach (p; 结果.程序头表)
    {
        if (p.类型 != ELF程序头类型.PT_LOAD)
            continue;
        if (p.文件大小 > ulong.max - p.虚拟地址)
            continue;
        const ulong 末端 = p.虚拟地址 + p.文件大小;
        if (虚拟地址 < p.虚拟地址 || 虚拟地址 > 末端)
            continue;
        if (长度 > 末端 - 虚拟地址)
            continue;
        const ulong 差值 = 虚拟地址 - p.虚拟地址;
        if (差值 > ulong.max - p.文件偏移)
            continue;
        文件偏移 = p.文件偏移 + 差值;
        return true;
    }
    return false;
}

bool 写出ELF抛异常(映像材料 材料)
{
    try
    {
        写出ELF(材料);
        return false;
    }
    catch (Exception)
    {
        return true;
    }
}

ulong 解码AArch64栈顶地址(const(ubyte)[] 字节, ulong 桩偏移)
{
    ulong 值 = 0;
    foreach (i; 0 .. 4)
    {
        const uint 指令 = 读u32(字节, 桩偏移 + i * 4);
        const uint 片段 = (指令 >> 5) & 0xFFFF;
        const uint 硬件 = (指令 >> 21) & 3;
        值 |= cast(ulong)片段 << (16 * 硬件);
    }
    return 值;
}

