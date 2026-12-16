module 后端.格式.PE;

import 后端.映像.映像材料;
import 后端.格式.二进制;

/// 写出 PE32+ 可执行文件。
///
/// 包含 DOS 头、PE 签名、COFF 头、PE32+ 可选头及 .text、.data 两个节。
/// .text 只读可执行并位于入口；.data 可读可写，容纳文本对象、全局变量、零填充内存
/// 和导入描述符、查找表、导入地址表、DLL 名与 Hint/Name 表。
/// 导入按 DLL 分组；空库名归入默认 C 运行时库 ucrtbase.dll；无导入时不填写数据目录[1]。
ubyte[] 写出PE(ref const 映像材料 材料)
{
    if (材料.格式 != 格式类型.PE32Plus)
        throw new Exception("PE 写出器：映像材料格式不是 PE32+。");
    if (材料.入口偏移 >= 材料.代码.length)
        throw new Exception("PE 写出器：入口偏移超出代码范围。");

    enum uint 节对齐 = 0x1000;
    enum uint 文件对齐 = 0x200;
    const 基址 = 材料.装载基址;
    const 机器 = 材料.架构 == 架构类型.x86_64 ? ushort(0x8664) : ushort(0xAA64);

    const uint PE偏移 = 0x80;
    const uint 可选头大小 = 240;
    const uint 节数 = 2;
    const uint 节表偏移 = PE偏移 + 4 + 20 + 可选头大小;
    const uint 头大小 = cast(uint)对齐向上(节表偏移 + 节数 * 40, 文件对齐);

    const uint 文本节RVA = 0x1000;
    const uint 文本原始偏移 = 0x200;
    const uint 文本虚拟大小 = cast(uint)材料.代码.length;
    const uint 文本原始大小 = cast(uint)对齐向上(文本虚拟大小, 文件对齐);
    const uint 数据节RVA = cast(uint)对齐向上(文本节RVA + 文本虚拟大小, 节对齐);
    const uint 数据原始偏移 = 文本原始偏移 + 文本原始大小;
    const uint 入口RVA = 文本节RVA + cast(uint)材料.入口偏移;
    const ulong 文本虚拟基址 = 基址 + 文本节RVA;
    const ulong 数据虚拟基址 = 基址 + 数据节RVA;

    auto 布局 = 构造数据区(材料);
    ubyte[] 数据初始 = 布局.字节.dup;

    导入组[] 组表;
    foreach (i, 导入; 材料.导入表)
    {
        const 库名 = 导入.库.length > 0 ? 导入.库 : "ucrtbase.dll";
        size_t 组号 = size_t.max;
        foreach (k, ref 组; 组表)
        {
            if (组.库名 == 库名)
            {
                组号 = k;
                break;
            }
        }
        if (组号 == size_t.max)
        {
            组表 ~= 导入组(库名, [cast(size_t)i]);
        }
        else
        {
            组表[组号].成员 ~= cast(size_t)i;
        }
    }

    ulong[] 槽偏移;
    槽偏移.length = 材料.导入表.length;
    ulong[] 提示名偏移;
    提示名偏移.length = 材料.导入表.length;
    uint 导入目录RVA = 0;
    uint 导入目录大小 = 0;
    ulong 数据原始长 = 数据初始.length;

    if (组表.length > 0)
    {
        const ulong 描述符区起始 = 对齐向上(数据初始.length, 8);
        const ulong 描述符区长度 = (组表.length + 1) * 20;
        foreach (gi, ref 组; 组表)
            组.描述符偏移 = 描述符区起始 + gi * 20;
        ulong 游标 = 对齐向上(描述符区起始 + 描述符区长度, 8);

        foreach (ref 组; 组表)
        {
            组.查找表偏移 = 游标;
            游标 += (组.成员.length + 1) * 8;
            游标 = 对齐向上(游标, 8);
        }
        foreach (ref 组; 组表)
        {
            组.地址表偏移 = 游标;
            foreach (k, 成员索引; 组.成员)
                槽偏移[成员索引] = 组.地址表偏移 + k * 8;
            游标 += (组.成员.length + 1) * 8;
            游标 = 对齐向上(游标, 8);
        }
        foreach (ref 组; 组表)
        {
            组.名称偏移 = 游标;
            游标 += 组.库名.length + 1;
        }
        foreach (i, 导入; 材料.导入表)
        {
            游标 = 对齐向上(游标, 2);
            提示名偏移[i] = 游标;
            游标 += 2 + 导入.名称.length + 1;
        }
        数据原始长 = 游标;
        导入目录RVA = 数据节RVA + cast(uint)(描述符区起始);
        导入目录大小 = cast(uint)描述符区长度;
    }

    const uint 数据虚拟大小 = cast(uint)(数据原始长 + 材料.保留内存);
    const uint 数据原始大小 = cast(uint)对齐向上(数据原始长 == 0 ? 1 : 数据原始长, 文件对齐);
    const uint 镜像大小 = cast(uint)对齐向上(数据节RVA +
        (数据虚拟大小 > 数据原始大小 ? 数据虚拟大小 : 数据原始大小), 节对齐);

    字节缓冲 数据缓冲;
    数据缓冲.追加(数据初始);
    数据缓冲.补零到(数据原始长);

    ubyte[] 代码字节 = 材料.代码.dup;

    foreach (ref 修正; 材料.修正表)
    {
        检查修正组合(修正);
        const 字段长 = 修正字段大小(修正.类型);
        const 目标 = 解析目标(修正, 材料, 布局, 槽偏移, 文本虚拟基址, 数据虚拟基址);
        if (修正.区域 == 所在区域.代码)
        {
            检查范围(代码字节, 修正.偏移, 字段长, "PE 代码修正");
            回填修正字段(代码字节, 修正.偏移, 修正.类型,
                文本虚拟基址 + 修正.偏移, 目标 + cast(ulong)修正.加数, "PE 代码修正");
        }
        else
        {
            检查范围(数据缓冲.数据, 修正.偏移, 字段长, "PE 数据修正");
            回填修正字段(数据缓冲.数据, 修正.偏移, 修正.类型,
                数据虚拟基址 + 修正.偏移, 目标 + cast(ulong)修正.加数, "PE 数据修正");
        }
    }

    if (组表.length > 0)
    {
        foreach (gi, ref 组; 组表)
        {
            const 描述符偏移 = 组.描述符偏移;
            写u32到(数据缓冲.数据, 描述符偏移 + 0,
                cast(uint)(数据节RVA + 组.查找表偏移), "PE 导入描述符");
            写u32到(数据缓冲.数据, 描述符偏移 + 4, 0, "PE 导入描述符");
            写u32到(数据缓冲.数据, 描述符偏移 + 8, 0, "PE 导入描述符");
            写u32到(数据缓冲.数据, 描述符偏移 + 12,
                cast(uint)(数据节RVA + 组.名称偏移), "PE 导入描述符");
            写u32到(数据缓冲.数据, 描述符偏移 + 16,
                cast(uint)(数据节RVA + 组.地址表偏移), "PE 导入描述符");

            foreach (k, 成员索引; 组.成员)
            {
                const 提示RVA = cast(ulong)(数据节RVA + 提示名偏移[成员索引]);
                写u64到(数据缓冲.数据, 组.查找表偏移 + k * 8, 提示RVA, "PE 查找表");
                写u64到(数据缓冲.数据, 组.地址表偏移 + k * 8, 提示RVA, "PE 导入地址表");
            }

            foreach (ci, 字符; 组.库名)
                写u8到(数据缓冲.数据, 组.名称偏移 + ci, cast(ubyte)字符, "PE DLL 名称");
            写u8到(数据缓冲.数据, 组.名称偏移 + 组.库名.length, 0, "PE DLL 名称");
        }
        foreach (i, 导入; 材料.导入表)
        {
            写u16到(数据缓冲.数据, 提示名偏移[i], 0, "PE 提示名");
            foreach (ci, 字符; 导入.名称)
                写u8到(数据缓冲.数据, 提示名偏移[i] + 2 + ci, cast(ubyte)字符, "PE 提示名");
            写u8到(数据缓冲.数据, 提示名偏移[i] + 2 + 导入.名称.length, 0, "PE 提示名");
        }
    }

    字节缓冲 文件;
    文件.写零(PE偏移);
    写u16到(文件.数据, 0, 0x5A4D, "PE DOS 头"); // MZ
    写u32到(文件.数据, 0x3C, PE偏移, "PE DOS 头"); // e_lfanew
    文件.写u32(0x00004550); // PE 签名

    // COFF 头。
    文件.写u16(机器);
    文件.写u16(cast(ushort)节数);
    文件.写u32(0); // TimeDateStamp
    文件.写u32(0); // PointerToSymbolTable
    文件.写u32(0); // NumberOfSymbols
    文件.写u16(cast(ushort)可选头大小);
    文件.写u16(0x0022); // EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE

    字节缓冲 可选;
    可选.写u16(0x20B); // PE32+
    可选.写u8(14);
    可选.写u8(0);
    可选.写u32(文本原始大小);
    可选.写u32(数据原始大小);
    可选.写u32(0);
    可选.写u32(入口RVA);
    可选.写u32(文本节RVA);
    可选.写u64(基址);
    可选.写u32(节对齐);
    可选.写u32(文件对齐);
    可选.写u16(6);
    可选.写u16(0);
    可选.写u16(0);
    可选.写u16(0);
    可选.写u16(6);
    可选.写u16(0);
    可选.写u32(0); // Win32VersionValue
    可选.写u32(镜像大小);
    可选.写u32(头大小);
    可选.写u32(0); // CheckSum
    可选.写u16(3); // CUI 子系统
    可选.写u16(0x8100); // NX_COMPAT | TERMINAL_SERVER_AWARE，固定基址不加动态基址位
    可选.写u64(0x100000); // 栈预留
    可选.写u64(0x1000); // 栈提交
    可选.写u64(0x100000); // 堆预留
    可选.写u64(0x1000); // 堆提交
    可选.写u32(0); // LoaderFlags
    可选.写u32(16); // NumberOfRvaAndSizes
    foreach (i; 0 .. 16)
    {
        if (i == 1 && 组表.length > 0)
        {
            可选.写u32(导入目录RVA);
            可选.写u32(导入目录大小);
        }
        else
        {
            可选.写u32(0);
            可选.写u32(0);
        }
    }
    if (可选.数据.length != 可选头大小)
        throw new Exception("PE 写出器：可选头大小计算错误。");
    文件.追加(可选.数据);

    写节头(文件, ".text", 文本虚拟大小, 文本节RVA, 文本原始大小, 文本原始偏移, 0x60000020);
    写节头(文件, ".data", 数据虚拟大小, 数据节RVA, 数据原始大小, 数据原始偏移, 0xC0000040);

    文件.补零到(头大小);
    文件.补零到(文本原始偏移);
    文件.追加(代码字节);
    文件.补零到(文本原始偏移 + 文本原始大小);
    文件.追加(数据缓冲.数据);
    文件.补零到(数据原始偏移 + 数据原始大小);
    return 文件.数据;
}

private struct 导入组
{
    string 库名;
    size_t[] 成员;
    ulong 描述符偏移;
    ulong 查找表偏移;
    ulong 地址表偏移;
    ulong 名称偏移;
}

private void 写节头(ref 字节缓冲 文件, string 名称, uint 虚拟大小, uint 虚拟地址,
    uint 原始大小, uint 原始偏移, uint 特征)
{
    foreach (i; 0 .. 8)
        文件.写u8(i < 名称.length ? cast(ubyte)名称[i] : 0);
    文件.写u32(虚拟大小);
    文件.写u32(虚拟地址);
    文件.写u32(原始大小);
    文件.写u32(原始偏移);
    文件.写u32(0); // PointerToRelocations
    文件.写u32(0); // PointerToLinenumbers
    文件.写u16(0); // NumberOfRelocations
    文件.写u16(0); // NumberOfLinenumbers
    文件.写u32(特征);
}

private ulong 解析目标(const ref 修正记录 修正, const ref 映像材料 材料,
    const ref 数据区布局 布局, const ulong[] 槽偏移, ulong 文本虚拟基址, ulong 数据虚拟基址)
{
    final switch (修正.目标)
    {
    case 目标种类.函数:
        if (修正.索引 >= 材料.函数表.length)
            throw new Exception("PE 写出器：函数表索引越界。");
        return 文本虚拟基址 + 材料.函数表[cast(size_t)修正.索引].偏移;
    case 目标种类.文本:
        if (修正.索引 >= 布局.文本偏移.length)
            throw new Exception("PE 写出器：文本表索引越界。");
        return 数据虚拟基址 + 布局.文本偏移[cast(size_t)修正.索引];
    case 目标种类.全局:
        if (修正.索引 >= 布局.全局偏移.length)
            throw new Exception("PE 写出器：全局表索引越界。");
        return 数据虚拟基址 + 布局.全局偏移[cast(size_t)修正.索引];
    case 目标种类.外部导入:
    case 目标种类.导入槽:
        if (修正.索引 >= 槽偏移.length)
            throw new Exception("PE 写出器：导入表索引越界。");
        return 数据虚拟基址 + 槽偏移[cast(size_t)修正.索引];
    }
}
