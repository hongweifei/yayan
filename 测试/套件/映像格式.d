module 套件.映像格式;

import 格式校验;
import 支持 : 断言;

import 后端.映像.映像材料;
import 后端.格式.ELF : 写出ELF;
import 后端.格式.PE : 写出PE;
import 后端.格式.MachO : 写出MachO;

/// 映像材料与三个可执行格式写出器的离线校验测试。
void 测试映像格式()
{
    测试PE();
    测试ELF();
    测试MachO();
}

private ushort 读u16(const(ubyte)[] 数据, ulong 偏移)
{
    return cast(ushort)(cast(ushort)数据[cast(size_t)偏移] |
        (cast(ushort)数据[cast(size_t)偏移 + 1] << 8));
}

private uint 读u32(const(ubyte)[] 数据, ulong 偏移)
{
    uint 值;
    foreach (i; 0 .. 4)
        值 |= cast(uint)数据[cast(size_t)偏移 + i] << (8 * i);
    return 值;
}

private ulong 读u64(const(ubyte)[] 数据, ulong 偏移)
{
    ulong 值;
    foreach (i; 0 .. 8)
        值 |= cast(ulong)数据[cast(size_t)偏移 + i] << (8 * i);
    return 值;
}

private int 读i32(const(ubyte)[] 数据, ulong 偏移)
{
    return cast(int)读u32(数据, 偏移);
}

private bool 字节等于(const(ubyte)[] 数据, ulong 偏移, string 文本)
{
    auto 期望 = cast(const(ubyte)[])文本;
    if (偏移 > 数据.length || 期望.length > 数据.length - 偏移)
        return false;
    foreach (i, 值; 期望)
        if (数据[cast(size_t)偏移 + i] != 值)
            return false;
    return true;
}

private string 读零结尾(const(ubyte)[] 数据, ulong 偏移)
{
    char[] 缓冲;
    while (偏移 < 数据.length && 数据[cast(size_t)偏移] != 0)
    {
        缓冲 ~= cast(char)数据[cast(size_t)偏移];
        偏移++;
    }
    return 缓冲.idup;
}

private ulong 测试对齐向上(ulong 值, ulong 对齐)
{
    if (对齐 <= 1)
        return 值;
    const 余数 = 值 % 对齐;
    return 余数 == 0 ? 值 : 值 + (对齐 - 余数);
}

private ulong 文本字节数(string 内容)
{
    const(ubyte)[] 字节 = cast(const(ubyte)[])内容;
    return cast(ulong)字节.length;
}

private ulong 测试文本偏移(const ref 映像材料 材料, size_t 索引)
{
    ulong 游标 = 0;
    foreach (i, 文本; 材料.文本表)
    {
        游标 = 测试对齐向上(游标, 8);
        if (i == 索引)
            return 游标;
        游标 += 8 + 文本字节数(文本.内容) + 1;
    }
    return 0;
}

private ulong 测试全局偏移(const ref 映像材料 材料, size_t 索引)
{
    ulong 游标 = 0;
    foreach (文本; 材料.文本表)
    {
        游标 = 测试对齐向上(游标, 8);
        游标 += 8 + 文本字节数(文本.内容) + 1;
    }
    foreach (i, 全局; 材料.全局表)
    {
        const 对齐 = 全局.对齐 == 0 ? 1 : 全局.对齐;
        游标 = 测试对齐向上(游标, 对齐);
        if (i == 索引)
            return 游标;
        游标 += 全局.总大小();
    }
    return 0;
}

private 修正记录 造修正(所在区域 区域, ulong 偏移, 修正类型 类型, 目标种类 目标,
    ulong 索引, long 加数 = 0)
{
    修正记录 记录;
    记录.区域 = 区域;
    记录.偏移 = 偏移;
    记录.类型 = 类型;
    记录.目标 = 目标;
    记录.索引 = 索引;
    记录.加数 = 加数;
    return 记录;
}

private void 写字节(ref ubyte[] 代码, ulong 偏移, ubyte 值)
{
    代码[cast(size_t)偏移] = 值;
}

private void 写双字(ref ubyte[] 代码, ulong 偏移, uint 值)
{
    foreach (i; 0 .. 4)
        代码[cast(size_t)偏移 + i] = cast(ubyte)((值 >> (8 * i)) & 0xFF);
}

private 映像材料 构造基础材料(架构类型 架构, 系统类型 系统, 格式类型 格式, ulong 基址)
{
    映像材料 材料;
    材料.架构 = 架构;
    材料.系统 = 系统;
    材料.格式 = 格式;
    材料.装载基址 = 基址;
    材料.文本表 = [文本常量("你好")];

    全局变量 计数;
    计数.名称 = "计数";
    计数.初始数据 = [cast(ubyte)0x2A, cast(ubyte)0, cast(ubyte)0, cast(ubyte)0];
    计数.零填充大小 = 4;
    计数.对齐 = 4;

    全局变量 指针变量;
    指针变量.名称 = "指针";
    指针变量.初始数据 = new ubyte[8];
    指针变量.对齐 = 8;
    材料.全局表 = [计数, 指针变量];

    材料.修正表 ~= 造修正(所在区域.数据, 测试全局偏移(材料, 1),
        修正类型.绝对64位地址, 目标种类.文本, 0, 8);
    return 材料;
}

private void 布置x86通用代码(ubyte[] 代码, ulong 长度, bool 含导入)
{
    // offset 0: ret 入口。
    写字节(代码, 0, 0xC3);
    // offset 8: mov rax, imm64（10..17 为文本地址占位）；18: ret。
    写字节(代码, 8, 0x48);
    写字节(代码, 9, 0xB8);
    写字节(代码, 18, 0xC3);
    // offset 24: call rel32（25..28 为函数地址占位）；29: ret。
    写字节(代码, 24, 0xE8);
    写字节(代码, 29, 0xC3);
    // offset 32: mov rax, imm64（34..41 为全局地址占位）；42: ret。
    写字节(代码, 32, 0x48);
    写字节(代码, 33, 0xB8);
    写字节(代码, 42, 0xC3);
    if (含导入)
    {
        // offset 48: call qword ptr [rip+disp32] -> 导入槽 0。
        写字节(代码, 48, 0xFF);
        写字节(代码, 49, 0x15);
        写字节(代码, 54, 0xC3);
        // offset 56: 同类间接调用 -> 外部导入 1。
        写字节(代码, 56, 0xFF);
        写字节(代码, 57, 0x15);
        写字节(代码, 62, 0xC3);
    }
    assert(代码.length >= 长度);
}

private 映像材料 构造PE材料(架构类型 架构, bool 含导入)
{
    auto 材料 = 构造基础材料(架构, 系统类型.windows, 格式类型.PE32Plus, 0x140000000);
    if (含导入)
    {
        材料.导入表 = [
            外部导入("kernel32.dll", "ExitProcess"),
            外部导入("user32.dll", "MessageBoxA"),
            外部导入("", "putchar"),
            外部导入("", "printf"),
        ];
    }
    if (架构 == 架构类型.x86_64)
    {
        材料.代码 = new ubyte[含导入 ? 72 : 48];
        布置x86通用代码(材料.代码, 材料.代码.length, 含导入);
        材料.函数表 = [
            函数条目("入口", 0),
            函数条目("辅助", 8),
            函数条目("读全局", 32),
        ];
        if (含导入)
        {
            材料.函数表 ~= 函数条目("导入调用", 48);
            材料.函数表 ~= 函数条目("导入调用二", 56);
        }
        材料.修正表 ~= [
            造修正(所在区域.代码, 10, 修正类型.绝对64位地址, 目标种类.文本, 0),
            造修正(所在区域.代码, 25, 修正类型.PC相对32位地址, 目标种类.函数, 1),
            造修正(所在区域.代码, 34, 修正类型.绝对64位地址, 目标种类.全局, 0),
        ];
        if (含导入)
        {
            材料.修正表 ~= [
                造修正(所在区域.代码, 50, 修正类型.导入槽相对32位, 目标种类.导入槽, 0),
                造修正(所在区域.代码, 58, 修正类型.PC相对32位地址, 目标种类.外部导入, 1),
                造修正(所在区域.代码, 64, 修正类型.导入槽绝对64位, 目标种类.导入槽, 1),
            ];
        }
    }
    else
    {
        材料.代码 = new ubyte[含导入 ? 56 : 40];
        写双字(材料.代码, 0, 0xD65F03C0); // ret
        写双字(材料.代码, 16, 0xD65F03C0);
        写双字(材料.代码, 32, 0xD65F03C0);
        材料.函数表 = [
            函数条目("入口", 0),
            函数条目("辅助", 8),
            函数条目("读全局", 24),
        ];
        if (含导入)
        {
            写双字(材料.代码, 40, 0x90000010); // adrp x16, #0
            写双字(材料.代码, 44, 0xF9400210); // ldr x16, [x16, #0]
            写双字(材料.代码, 48, 0xD63F0200); // blr x16
            写双字(材料.代码, 52, 0xD65F03C0); // ret
            材料.函数表 ~= 函数条目("导入调用", 40);
        }
        材料.修正表 ~= [
            造修正(所在区域.代码, 8, 修正类型.绝对64位地址, 目标种类.文本, 0),
            造修正(所在区域.代码, 24, 修正类型.绝对64位地址, 目标种类.全局, 0),
        ];
        if (含导入)
            材料.修正表 ~= 造修正(所在区域.代码, 40, 修正类型.导入槽装载, 目标种类.导入槽, 0);
    }
    return 材料;
}

private 映像材料 构造ELF材料(架构类型 架构, bool 裸机)
{
    auto 材料 = 构造基础材料(架构,
        裸机 ? 系统类型.baremetal : 系统类型.linux, 格式类型.ELF64, 0x400000);
    材料.裸机 = 裸机;
    if (裸机)
    {
        材料.栈顶偏移 = 0x8000;
        材料.保留内存 = 0x4000;
    }
    if (架构 == 架构类型.x86_64)
    {
        材料.代码 = new ubyte[48];
        布置x86通用代码(材料.代码, 48, false);
        材料.函数表 = [
            函数条目("入口", 0),
            函数条目("辅助", 8),
            函数条目("读全局", 32),
        ];
        材料.修正表 ~= [
            造修正(所在区域.代码, 10, 修正类型.绝对64位地址, 目标种类.文本, 0),
            造修正(所在区域.代码, 25, 修正类型.PC相对32位地址, 目标种类.函数, 1),
            造修正(所在区域.代码, 34, 修正类型.绝对64位地址, 目标种类.全局, 0),
        ];
    }
    else
    {
        材料.代码 = new ubyte[40];
        写双字(材料.代码, 0, 0xD65F03C0);
        写双字(材料.代码, 16, 0xD65F03C0);
        写双字(材料.代码, 32, 0xD65F03C0);
        材料.函数表 = [
            函数条目("入口", 0),
            函数条目("辅助", 8),
            函数条目("读全局", 24),
        ];
        材料.修正表 ~= [
            造修正(所在区域.代码, 8, 修正类型.绝对64位地址, 目标种类.文本, 0),
            造修正(所在区域.代码, 24, 修正类型.绝对64位地址, 目标种类.全局, 0),
        ];
    }
    return 材料;
}

private 映像材料 构造MachO材料(架构类型 架构)
{
    auto 材料 = 构造基础材料(架构, 系统类型.macos, 格式类型.MachO64, 0x100000000);
    材料.导入表 = [
        外部导入("/usr/lib/libSystem.B.dylib", "_puts"),
        外部导入("/usr/lib/libSystem.B.dylib", "_exit"),
    ];
    if (架构 == 架构类型.x86_64)
    {
        材料.代码 = new ubyte[64];
        布置x86通用代码(材料.代码, 64, true);
        材料.函数表 = [
            函数条目("入口", 0),
            函数条目("辅助", 8),
            函数条目("读全局", 32),
            函数条目("导入调用", 48),
            函数条目("导入调用二", 56),
        ];
        材料.修正表 ~= [
            造修正(所在区域.代码, 10, 修正类型.绝对64位地址, 目标种类.文本, 0),
            造修正(所在区域.代码, 25, 修正类型.PC相对32位地址, 目标种类.函数, 1),
            造修正(所在区域.代码, 34, 修正类型.绝对64位地址, 目标种类.全局, 0),
            造修正(所在区域.代码, 49, 修正类型.PC相对32位地址, 目标种类.外部导入, 0),
            造修正(所在区域.代码, 57, 修正类型.PC相对32位地址, 目标种类.外部导入, 1),
        ];
    }
    else
    {
        材料.代码 = new ubyte[64];
        写双字(材料.代码, 0, 0xD65F03C0);
        写双字(材料.代码, 16, 0xD65F03C0);
        写双字(材料.代码, 32, 0xD65F03C0);
        写双字(材料.代码, 40, 0x90000010);
        写双字(材料.代码, 44, 0xF9400210);
        写双字(材料.代码, 48, 0xD63F0200);
        写双字(材料.代码, 52, 0xD65F03C0);
        材料.函数表 = [
            函数条目("入口", 0),
            函数条目("辅助", 8),
            函数条目("读全局", 24),
            函数条目("导入调用", 40),
        ];
        材料.修正表 ~= [
            造修正(所在区域.代码, 8, 修正类型.绝对64位地址, 目标种类.文本, 0),
            造修正(所在区域.代码, 24, 修正类型.绝对64位地址, 目标种类.全局, 0),
            造修正(所在区域.代码, 40, 修正类型.导入槽装载, 目标种类.导入槽, 0),
            造修正(所在区域.代码, 56, 修正类型.导入槽绝对64位, 目标种类.导入槽, 1),
        ];
    }
    return 材料;
}

private ulong 解码ADRP装载(uint adrp, uint ldr, ulong 指令地址)
{
    long 页基 = cast(long)(指令地址 & ~0xFFFUL);
    long 立即 = (cast(long)((adrp >> 5) & 0x7FFFF) << 2) |
        cast(long)((adrp >> 29) & 3);
    if ((立即 & (1L << 20)) != 0)
        立即 -= 1L << 21;
    ulong 页 = cast(ulong)(页基 + (立即 << 12));
    ulong 页内 = (ldr >> 10) & 0xFFF;
    return 页 + 页内;
}

private bool 映射PE(const ref PE检查结果 结果, uint rva, out ulong 文件偏移)
{
    文件偏移 = 0;
    foreach (s; 结果.节段表)
    {
        const ulong 跨度 = s.虚拟大小 > s.原始大小 ? s.虚拟大小 : s.原始大小;
        if (rva >= s.虚拟地址 && cast(ulong)rva < cast(ulong)s.虚拟地址 + 跨度)
        {
            const ulong 差 = rva - s.虚拟地址;
            if (差 >= s.原始大小)
                return false;
            文件偏移 = cast(ulong)s.原始偏移 + 差;
            return true;
        }
    }
    return false;
}

private PE节段 找PE节(ref PE检查结果 结果, string 名称)
{
    foreach (s; 结果.节段表)
        if (s.名称 == 名称)
            return s;
    assert(false, "PE 测试：找不到节 " ~ 名称);
    return PE节段.init;
}

private bool 找ELF段(const ref ELF检查结果 结果, bool 可执行, out ELF程序头 目标)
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

private bool 找MachO段(ref MachO检查结果 结果, string 名称, out MachO段 目标)
{
    foreach (s; 结果.段表)
    {
        if (s.名称 == 名称)
        {
            目标 = s;
            return true;
        }
    }
    return false;
}

private bool 找MachO节(ref MachO段 段, string 名称, out MachO节 目标)
{
    foreach (s; 段.节表)
    {
        if (s.节名 == 名称)
        {
            目标 = s;
            return true;
        }
    }
    return false;
}

private struct 命令摘要
{
    bool 有动态信息;
    uint 绑定偏移;
    uint 绑定大小;
    bool 有构建版本;
    uint 构建平台;
    uint 最小版本;
    bool 有代码签名;
    uint 签名偏移;
    uint 签名大小;
    string[] 库名;
    uint 命令数;
}

private 命令摘要 解析MachO命令(const(ubyte)[] 字节, const ref MachO检查结果 结果)
{
    命令摘要 摘要;
    ulong 当前 = 32;
    foreach (i; 0 .. 结果.装载命令数量)
    {
        const uint 命令 = 读u32(字节, 当前);
        const uint 大小 = 读u32(字节, 当前 + 4);
        摘要.命令数++;
        if (命令 == 0x80000022) // LC_DYLD_INFO_ONLY
        {
            摘要.有动态信息 = true;
            摘要.绑定偏移 = 读u32(字节, 当前 + 16);
            摘要.绑定大小 = 读u32(字节, 当前 + 20);
        }
        else if (命令 == 0xC) // LC_LOAD_DYLIB
        {
            const uint 名称偏移 = 读u32(字节, 当前 + 8);
            摘要.库名 ~= 读零结尾(字节, 当前 + 名称偏移);
        }
        else if (命令 == 0x32) // LC_BUILD_VERSION
        {
            摘要.有构建版本 = true;
            摘要.构建平台 = 读u32(字节, 当前 + 8);
            摘要.最小版本 = 读u32(字节, 当前 + 12);
        }
        else if (命令 == 0x1D) // LC_CODE_SIGNATURE
        {
            摘要.有代码签名 = true;
            摘要.签名偏移 = 读u32(字节, 当前 + 8);
            摘要.签名大小 = 读u32(字节, 当前 + 12);
        }
        if (大小 < 8)
            break;
        当前 += 大小;
    }
    return 摘要;
}

private struct 绑定项
{
    string 符号;
    uint 序号;
    uint 段索引;
    ulong 段偏移;
    ubyte 类型;
}

private ulong 读ULEB(const(ubyte)[] 字节, ref ulong 位置, ulong 结束)
{
    ulong 值 = 0;
    uint 移位 = 0;
    while (位置 < 结束)
    {
        const ubyte 字节值 = 字节[cast(size_t)位置++];
        值 |= cast(ulong)(字节值 & 0x7F) << 移位;
        if ((字节值 & 0x80) == 0)
            break;
        移位 += 7;
    }
    return 值;
}

private 绑定项[] 解析绑定流(const(ubyte)[] 字节, ulong 起始, ulong 长度)
{
    绑定项[] 结果;
    ulong 位置 = 起始;
    const ulong 结束 = 起始 + 长度;
    uint 序号 = 0;
    uint 段索引 = 0;
    ulong 段偏移 = 0;
    ubyte 类型 = 0;
    string 符号;
    while (位置 < 结束)
    {
        const ubyte 操作 = 字节[cast(size_t)位置++];
        if (操作 == 0x00)
            break;
        if ((操作 & 0xF0) == 0x10)
            序号 = 操作 & 0x0F;
        else if ((操作 & 0xF0) == 0x30)
            序号 = cast(uint)读ULEB(字节, 位置, 结束);
        else if (操作 == 0x40)
        {
            char[] 缓冲;
            while (位置 < 结束 && 字节[cast(size_t)位置] != 0)
                缓冲 ~= cast(char)字节[cast(size_t)位置++];
            if (位置 < 结束)
                位置++;
            符号 = 缓冲.idup;
        }
        else if ((操作 & 0xF0) == 0x50)
            类型 = 操作 & 0x0F;
        else if ((操作 & 0xF0) == 0x70)
        {
            段索引 = 操作 & 0x0F;
            段偏移 = 读ULEB(字节, 位置, 结束);
        }
        else if (操作 == 0x90)
            结果 ~= 绑定项(符号, 序号, 段索引, 段偏移, 类型);
        else
            break;
    }
    return 结果;
}

private void 测试PE()
{
    // 无导入的 PE。
    {
        auto 材料 = 构造PE材料(架构类型.x86_64, false);
        auto 字节 = 写出PE(材料);
        auto 结果 = 校验PE(字节);
        断言(结果.通过(), "PE x86_64 无导入：校验问题集为空");
        断言(结果.机器类型 == PE机器类型.x86_64, "PE x86_64 无导入：机器类型 0x8664");
        断言(结果.节段数量 == 2 && 结果.节段表.length == 2, "PE x86_64 无导入：两个节");
        断言(!结果.存在导入目录 && 结果.导入表.length == 0, "PE x86_64 无导入：无导入目录");
        断言(结果.入口RVA == 0x1000 + 材料.入口偏移, "PE x86_64 无导入：入口 RVA");
        断言(结果.镜像基址 == 材料.装载基址, "PE x86_64 无导入：镜像基址");

        const 文本节 = 找PE节(结果, ".text");
        const 数据节 = 找PE节(结果, ".data");
        const 数据虚拟地址 = 结果.镜像基址 + 数据节.虚拟地址;
        const ulong 文本长度 = 文本字节数("你好");
        断言(文本节.可执行 && !文本节.可写, "PE x86_64 无导入：.text 可执行");
        断言(数据节.可写 && !数据节.可执行, "PE x86_64 无导入：.data 可写");
        断言(数据节.虚拟大小 == 32 && 数据节.原始大小 == 0x200, "PE x86_64 无导入：.data 大小");
        断言(读u64(字节, 数据节.原始偏移) == 文本长度, "PE 文本对象：长度字段");
        断言(字节等于(字节, 数据节.原始偏移 + 8, "你好"), "PE 文本对象：UTF-8 字节");
        断言(字节[cast(size_t)(数据节.原始偏移 + 8 + 文本长度)] == 0, "PE 文本对象：零终止");
        断言(字节[cast(size_t)(数据节.原始偏移 + 测试全局偏移(材料, 0))] == 0x2A,
            "PE 全局变量：初始数据");
        断言(读u64(字节, 数据节.原始偏移 + 测试全局偏移(材料, 1)) == 数据虚拟地址 + 8,
            "PE 数据修正：全局指针指向文本字节");
        断言(读u64(字节, 文本节.原始偏移 + 10) == 数据虚拟地址 + 测试文本偏移(材料, 0),
            "PE 代码修正：绝对文本地址");
        断言(读u64(字节, 文本节.原始偏移 + 34) == 数据虚拟地址 + 测试全局偏移(材料, 0),
            "PE 代码修正：绝对全局地址");
        断言(读i32(字节, 文本节.原始偏移 + 25) == -21, "PE 代码修正：函数间相对调用");
        断言(字节[cast(size_t)文本节.原始偏移] == 0xC3, "PE 入口代码为 ret");
    }

    // 有导入的 PE（x86_64）：按 DLL 分组并回读导入表。
    {
        auto 材料 = 构造PE材料(架构类型.x86_64, true);
        auto 字节 = 写出PE(材料);
        auto 结果 = 校验PE(字节);
        断言(结果.通过(), "PE x86_64 有导入：校验问题集为空");
        断言(结果.存在导入目录 && 结果.导入目录大小 > 0, "PE x86_64 有导入：数据目录[1]");
        断言(结果.导入表.length == 3, "PE x86_64 有导入：三个 DLL 组");
        if (结果.导入表.length == 3)
        {
            断言(结果.导入表[0].名称 == "kernel32.dll" &&
                结果.导入表[0].函数名.length == 1 &&
                结果.导入表[0].函数名[0] == "ExitProcess",
                "PE 导入表：kernel32.dll!ExitProcess");
            断言(结果.导入表[1].名称 == "user32.dll" &&
                结果.导入表[1].函数名.length == 1 &&
                结果.导入表[1].函数名[0] == "MessageBoxA",
                "PE 导入表：user32.dll!MessageBoxA");
            断言(结果.导入表[2].名称 == "ucrtbase.dll" &&
                结果.导入表[2].函数名.length == 2 &&
                结果.导入表[2].函数名[0] == "putchar" &&
                结果.导入表[2].函数名[1] == "printf",
                "PE 导入表：空库名归入 ucrtbase.dll 并保留 putchar/printf");
        }

        const 文本节 = 找PE节(结果, ".text");
        const 数据节 = 找PE节(结果, ".data");
        const ulong 文本原始 = 文本节.原始偏移;
        const ulong 文本虚拟 = 结果.镜像基址 + 文本节.虚拟地址;
        const ulong 数据虚拟 = 结果.镜像基址 + 数据节.虚拟地址;

        断言(读u64(字节, 文本原始 + 10) == 数据虚拟 + 测试文本偏移(材料, 0),
            "PE 有导入：绝对文本回填");
        断言(读u64(字节, 文本原始 + 34) == 数据虚拟 + 测试全局偏移(材料, 0),
            "PE 有导入：绝对全局回填");
        断言(读u64(字节, 数据节.原始偏移 + 测试全局偏移(材料, 1)) == 数据虚拟 + 8,
            "PE 有导入：数据修正回填");

        // 第一条导入调用（导入槽 0）：FF 15 disp32 的 32 位位移指向 IAT 槽。
        {
            const int 位移 = 读i32(字节, 文本原始 + 50);
            const ulong 槽地址 = 文本虚拟 + 54 + cast(long)位移;
            const uint 槽RVA = cast(uint)(槽地址 - 结果.镜像基址);
            ulong 槽文件偏移;
            断言(映射PE(结果, 槽RVA, 槽文件偏移), "PE 导入调用：槽 RVA 位于 .data");
            if (槽文件偏移 != 0)
            {
                const ulong 提示RVA = 读u64(字节, 槽文件偏移);
                ulong 提示文件偏移;
                断言(映射PE(结果, cast(uint)提示RVA, 提示文件偏移) &&
                    读零结尾(字节, 提示文件偏移 + 2) == "ExitProcess",
                    "PE 导入调用：IAT 槽指向 ExitProcess 提示名");
            }
        }
        // 第二条导入调用（外部导入 1）：PC 相对修正解析到 MessageBoxA 的 IAT 槽。
        {
            const int 位移 = 读i32(字节, 文本原始 + 58);
            const ulong 槽地址 = 文本虚拟 + 62 + cast(long)位移;
            断言(读u64(字节, 文本原始 + 64) == 槽地址,
                "PE 导入槽绝对64位：指向第二个 IAT 槽");
            const uint 槽RVA = cast(uint)(槽地址 - 结果.镜像基址);
            ulong 槽文件偏移;
            断言(映射PE(结果, 槽RVA, 槽文件偏移), "PE 外部导入调用：槽 RVA 位于 .data");
            if (槽文件偏移 != 0)
            {
                const ulong 提示RVA = 读u64(字节, 槽文件偏移);
                ulong 提示文件偏移;
                断言(映射PE(结果, cast(uint)提示RVA, 提示文件偏移) &&
                    读零结尾(字节, 提示文件偏移 + 2) == "MessageBoxA",
                    "PE 外部导入调用：IAT 槽指向 MessageBoxA 提示名");
            }
        }
    }

    // 有导入的 PE（AArch64）：ADRP+LDR 装载修正指向 IAT 槽。
    {
        auto 材料 = 构造PE材料(架构类型.aarch64, true);
        auto 字节 = 写出PE(材料);
        auto 结果 = 校验PE(字节);
        断言(结果.通过(), "PE aarch64 有导入：校验问题集为空");
        断言(结果.机器类型 == PE机器类型.arm64, "PE aarch64：机器类型 0xAA64");
        断言(结果.导入表.length == 3, "PE aarch64：导入表三组");
        if (结果.导入表.length == 3)
            断言(结果.导入表[2].名称 == "ucrtbase.dll" &&
                结果.导入表[2].函数名.length == 2 &&
                结果.导入表[2].函数名[0] == "putchar" &&
                结果.导入表[2].函数名[1] == "printf",
                "PE aarch64：空库名归入 ucrtbase.dll");
        const 文本节 = 找PE节(结果, ".text");
        const 数据节 = 找PE节(结果, ".data");
        const ulong 文本原始 = 文本节.原始偏移;
        const ulong 数据虚拟 = 结果.镜像基址 + 数据节.虚拟地址;
        const ulong 代码虚拟 = 结果.镜像基址 + 文本节.虚拟地址;
        const uint adrp = 读u32(字节, 文本原始 + 40);
        const uint ldr = 读u32(字节, 文本原始 + 44);
        断言((adrp & 0x9F000000u) == 0x90000000u && (adrp & 0x1Fu) == 16,
            "PE aarch64：ADRP x16 占位保持");
        断言((ldr & 0xFFC00000u) == 0xF9400000u &&
            (ldr & 0x1Fu) == 16 && ((ldr >> 5) & 0x1Fu) == 16,
            "PE aarch64：LDR x16 占位保持");
        const ulong 槽地址 = 解码ADRP装载(adrp, ldr, 代码虚拟 + 40);
        const uint 槽RVA = cast(uint)(槽地址 - 结果.镜像基址);
        ulong 槽文件偏移;
        断言(映射PE(结果, 槽RVA, 槽文件偏移), "PE aarch64 装载修正：槽 RVA 位于 .data");
        if (槽文件偏移 != 0)
        {
            const ulong 提示RVA = 读u64(字节, 槽文件偏移);
            ulong 提示文件偏移;
            断言(映射PE(结果, cast(uint)提示RVA, 提示文件偏移) &&
                读零结尾(字节, 提示文件偏移 + 2) == "ExitProcess",
                "PE aarch64 装载修正：IAT 槽指向 ExitProcess");
        }
        断言(读u64(字节, 文本原始 + 8) == 数据虚拟 + 测试文本偏移(材料, 0),
            "PE aarch64：绝对文本回填");
        断言(读u64(字节, 文本原始 + 24) == 数据虚拟 + 测试全局偏移(材料, 0),
            "PE aarch64：绝对全局回填");
    }
}

private void 测试ELF()
{
    // Linux x86_64。
    {
        auto 材料 = 构造ELF材料(架构类型.x86_64, false);
        auto 字节 = 写出ELF(材料);
        auto 结果 = 校验ELF(字节);
        断言(结果.通过(), "ELF linux x86_64：校验问题集为空");
        断言(结果.文件类型 == 2 && 结果.机器类型 == ELF机器类型.x86_64,
            "ELF linux x86_64：ET_EXEC 与机器类型 62");
        断言(结果.存在PT_GNU_STACK && !结果.栈可执行,
            "ELF linux x86_64：PT_GNU_STACK 不可执行");

        ELF程序头 可执行段;
        ELF程序头 数据段;
        断言(找ELF段(结果, true, 可执行段) && 找ELF段(结果, false, 数据段),
            "ELF linux x86_64：可执行段与可写段");
        断言(结果.入口地址 >= 可执行段.虚拟地址 &&
            结果.入口地址 < 可执行段.虚拟地址 + 可执行段.内存大小,
            "ELF linux x86_64：入口位于可执行段");
        断言(可执行段.权限 == (ELF权限.可执行 | ELF权限.可读) &&
            数据段.权限 == (ELF权限.可写 | ELF权限.可读),
            "ELF linux x86_64：段权限");
        断言(数据段.文件大小 == 32 && 数据段.内存大小 == 32,
            "ELF linux x86_64：数据段大小");

        const ulong 基址 = 材料.装载基址;
        const ulong 桩偏移 = 结果.入口地址 - 基址;
        断言(桩偏移 == 240, "ELF linux x86_64：入口桩偏移");
        断言(字节[cast(size_t)桩偏移] == 0x48 &&
            字节[cast(size_t)桩偏移 + 1] == 0x8B &&
            字节[cast(size_t)桩偏移 + 2] == 0x3C &&
            字节[cast(size_t)桩偏移 + 3] == 0x24,
            "ELF linux x86_64：入口桩取 argc");
        断言(字节[cast(size_t)桩偏移 + 30] == 0x0F &&
            字节[cast(size_t)桩偏移 + 31] == 0x05,
            "ELF linux x86_64：入口桩以 syscall 退出");
        const ulong 代码偏移 = 测试对齐向上(桩偏移 + 32, 16);
        const int 调用位移 = 读i32(字节, 桩偏移 + 19);
        断言(基址 + 桩偏移 + 23 + cast(long)调用位移 ==
            基址 + 代码偏移 + 材料.入口偏移,
            "ELF linux x86_64：入口桩调用映像入口");

        const ulong 数据虚拟 = 数据段.虚拟地址;
        const ulong 数据文件 = 数据段.文件偏移;
        const ulong 文本长度 = 文本字节数("你好");
        断言(读u64(字节, 数据文件) == 文本长度 &&
            字节等于(字节, 数据文件 + 8, "你好") &&
            字节[cast(size_t)(数据文件 + 8 + 文本长度)] == 0,
            "ELF 文本对象布局");
        断言(读u64(字节, 数据文件 + 测试全局偏移(材料, 1)) == 数据虚拟 + 8,
            "ELF 数据修正：全局指针指向文本字节");
        断言(读u64(字节, 代码偏移 + 10) == 数据虚拟 + 测试文本偏移(材料, 0),
            "ELF 代码修正：绝对文本地址");
        断言(读u64(字节, 代码偏移 + 34) == 数据虚拟 + 测试全局偏移(材料, 0),
            "ELF 代码修正：绝对全局地址");
        断言(读i32(字节, 代码偏移 + 25) == -21, "ELF 代码修正：函数间相对调用");
        断言(字节[cast(size_t)代码偏移] == 0xC3, "ELF 入口代码为 ret");
    }

    // Linux AArch64。
    {
        auto 材料 = 构造ELF材料(架构类型.aarch64, false);
        auto 字节 = 写出ELF(材料);
        auto 结果 = 校验ELF(字节);
        断言(结果.通过(), "ELF linux aarch64：校验问题集为空");
        断言(结果.文件类型 == 2 && 结果.机器类型 == ELF机器类型.aarch64,
            "ELF linux aarch64：ET_EXEC 与机器类型 183");
        ELF程序头 可执行段;
        ELF程序头 数据段;
        断言(找ELF段(结果, true, 可执行段) && 找ELF段(结果, false, 数据段),
            "ELF linux aarch64：可执行段与可写段");
        const ulong 桩偏移 = 结果.入口地址 - 材料.装载基址;
        断言(桩偏移 == 240, "ELF linux aarch64：入口桩偏移");
        断言(读u32(字节, 桩偏移 + 0) == 0xF94003E0 &&
            读u32(字节, 桩偏移 + 4) == 0x910023E1 &&
            读u32(字节, 桩偏移 + 8) == 0x8B000C22 &&
            读u32(字节, 桩偏移 + 12) == 0x91002042,
            "ELF linux aarch64：入口桩取参数");
        const ulong 代码偏移 = 测试对齐向上(桩偏移 + 28, 16);
        const long 分支差 = cast(long)代码偏移 - cast(long)(桩偏移 + 16);
        const uint 期望分支 = 0x94000000u | cast(uint)((分支差 >> 2) & 0x03FFFFFF);
        断言(读u32(字节, 桩偏移 + 16) == 期望分支,
            "ELF linux aarch64：入口桩调用映像入口");
        断言(读u32(字节, 桩偏移 + 20) == 0xD2800BA8 &&
            读u32(字节, 桩偏移 + 24) == 0xD4000001,
            "ELF linux aarch64：入口桩退出");

        const ulong 数据虚拟 = 数据段.虚拟地址;
        const ulong 数据文件 = 数据段.文件偏移;
        断言(读u64(字节, 代码偏移 + 8) == 数据虚拟 + 测试文本偏移(材料, 0),
            "ELF aarch64 代码修正：绝对文本地址");
        断言(读u64(字节, 代码偏移 + 24) == 数据虚拟 + 测试全局偏移(材料, 0),
            "ELF aarch64 代码修正：绝对全局地址");
        断言(读u64(字节, 数据文件 + 测试全局偏移(材料, 1)) == 数据虚拟 + 8,
            "ELF aarch64 数据修正：全局指针");
        断言(读u32(字节, 代码偏移) == 0xD65F03C0, "ELF aarch64 入口代码为 ret");
    }

    // 裸机 x86_64：栈顶设置桩与保留内存。
    {
        auto 材料 = 构造ELF材料(架构类型.x86_64, true);
        auto 字节 = 写出ELF(材料);
        auto 结果 = 校验ELF(字节);
        断言(结果.通过(), "ELF 裸机 x86_64：校验问题集为空");
        断言(结果.文件类型 == 2 && 结果.机器类型 == ELF机器类型.x86_64,
            "ELF 裸机 x86_64：ET_EXEC 与机器类型 62");
        ELF程序头 可执行段;
        ELF程序头 数据段;
        断言(找ELF段(结果, true, 可执行段) && 找ELF段(结果, false, 数据段),
            "ELF 裸机 x86_64：可执行段与可写段");
        const ulong 基址 = 材料.装载基址;
        const ulong 桩偏移 = 结果.入口地址 - 基址;
        断言(桩偏移 == 240, "ELF 裸机 x86_64：入口桩偏移");
        断言(字节[cast(size_t)桩偏移] == 0x48 &&
            字节[cast(size_t)桩偏移 + 1] == 0xBC,
            "ELF 裸机 x86_64：mov rsp, imm64 指令");
        断言(读u64(字节, 桩偏移 + 2) == 基址 + 0x8000,
            "ELF 裸机 x86_64：栈顶偏移回填");
        const ulong 代码偏移 = 测试对齐向上(桩偏移 + 17, 16);
        const int 调用位移 = 读i32(字节, 桩偏移 + 11);
        断言(基址 + 桩偏移 + 15 + cast(long)调用位移 ==
            基址 + 代码偏移 + 材料.入口偏移,
            "ELF 裸机 x86_64：入口桩调用映像入口");
        断言(字节[cast(size_t)桩偏移 + 15] == 0xEB &&
            字节[cast(size_t)桩偏移 + 16] == 0xFE,
            "ELF 裸机 x86_64：返回后原地循环");
        断言(数据段.文件大小 == 32 && 数据段.内存大小 == 32 + 0x4000,
            "ELF 裸机 x86_64：保留内存计入数据段内存大小");
        断言(读u64(字节, 数据段.文件偏移 + 测试全局偏移(材料, 1)) ==
            数据段.虚拟地址 + 8,
            "ELF 裸机 x86_64：数据修正回填");

        // 栈顶偏移为零时取可写段末尾（含保留内存）。
        auto 材料二 = 构造ELF材料(架构类型.x86_64, true);
        材料二.栈顶偏移 = 0;
        auto 字节二 = 写出ELF(材料二);
        auto 结果二 = 校验ELF(字节二);
        断言(结果二.通过(), "ELF 裸机默认栈顶：校验问题集为空");
        ELF程序头 数据段二;
        断言(找ELF段(结果二, false, 数据段二), "ELF 裸机默认栈顶：找到可写段");
        const ulong 桩二 = 结果二.入口地址 - 材料二.装载基址;
        断言(读u64(字节二, 桩二 + 2) ==
            材料二.装载基址 + 数据段二.文件偏移 + 数据段二.内存大小,
            "ELF 裸机默认栈顶：取可写段末尾含保留内存");
    }
}

private void 测试MachO()
{
    // Mach-O x86_64。
    {
        auto 材料 = 构造MachO材料(架构类型.x86_64);
        auto 字节 = 写出MachO(材料);
        auto 结果 = 校验MachO(字节, true);
        断言(结果.通过(), "Mach-O x86_64：校验问题集为空");
        断言(结果.CPU类型 == MachO常量.CPU_X86_64 &&
            结果.文件类型 == MachO常量.文件类型可执行,
            "Mach-O x86_64：CPU 与文件类型");
        断言(结果.段表.length == 4, "Mach-O x86_64：四段结构");
        断言(!结果.存在代码签名, "Mach-O x86_64：不生成代码签名");

        MachO段 页零段;
        MachO段 文本段;
        MachO段 数据段;
        MachO段 链接段;
        断言(找MachO段(结果, "__PAGEZERO", 页零段) &&
            找MachO段(结果, "__TEXT", 文本段) &&
            找MachO段(结果, "__DATA", 数据段) &&
            找MachO段(结果, "__LINKEDIT", 链接段),
            "Mach-O x86_64：__PAGEZERO/__TEXT/__DATA/__LINKEDIT");
        断言(页零段.虚拟地址 == 0 && 页零段.虚拟大小 == 材料.装载基址,
            "Mach-O x86_64：__PAGEZERO 范围");

        MachO节 代码节;
        MachO节 桩节;
        MachO节 数据节;
        MachO节 得到节;
        断言(找MachO节(文本段, "__text", 代码节) &&
            找MachO节(文本段, "__stubs", 桩节) &&
            找MachO节(数据段, "__data", 数据节) &&
            找MachO节(数据段, "__got", 得到节),
            "Mach-O x86_64：__text/__stubs/__data/__got 节");
        断言(代码节.大小 == 材料.代码.length &&
            代码节.文件偏移 == 结果.MAIN入口偏移 - 材料.入口偏移 &&
            代码节.地址 == 文本段.虚拟地址 + 代码节.文件偏移,
            "Mach-O x86_64：__text 布局");
        断言(数据节.大小 == 32 && 得到节.大小 == 16,
            "Mach-O x86_64：__data 与 __got 大小");

        const 命令摘要 摘要 = 解析MachO命令(字节, 结果);
        断言(摘要.有动态信息 && 摘要.绑定大小 > 0,
            "Mach-O x86_64：LC_DYLD_INFO_ONLY 绑定流");
        断言(摘要.库名.length == 1 && 摘要.库名[0] == "/usr/lib/libSystem.B.dylib",
            "Mach-O x86_64：LC_LOAD_DYLIB libSystem");
        断言(摘要.有构建版本 && 摘要.构建平台 == 1 && 摘要.最小版本 != 0,
            "Mach-O x86_64：LC_BUILD_VERSION");
        断言(结果.存在MAIN入口 &&
            结果.MAIN入口偏移 == 代码节.文件偏移 + 材料.入口偏移,
            "Mach-O x86_64：LC_MAIN 入口偏移");

        const ulong 数据虚拟 = 数据段.虚拟地址;
        const ulong 代码文件 = 代码节.文件偏移;
        断言(读u64(字节, 代码文件 + 10) == 数据虚拟 + 测试文本偏移(材料, 0),
            "Mach-O x86_64：绝对文本回填");
        断言(读u64(字节, 代码文件 + 34) == 数据虚拟 + 测试全局偏移(材料, 0),
            "Mach-O x86_64：绝对全局回填");
        断言(读i32(字节, 代码文件 + 25) == -21,
            "Mach-O x86_64：函数间相对调用");
        断言(读u64(字节, 数据节.文件偏移 + 测试全局偏移(材料, 1)) == 数据虚拟 + 8,
            "Mach-O x86_64：数据修正回填");

        // 代码中的 PC 相对修正指向 __stubs。
        {
            const int 位移 = 读i32(字节, 代码文件 + 49);
            const ulong 目标 = 代码节.地址 + 53 + cast(long)位移;
            断言(目标 == 桩节.地址, "Mach-O x86_64：外部导入 0 调用指向桩");
            const int 位移二 = 读i32(字节, 代码文件 + 57);
            const ulong 目标二 = 代码节.地址 + 61 + cast(long)位移二;
            断言(目标二 == 桩节.地址 + 6, "Mach-O x86_64：外部导入 1 调用指向桩");
        }
        // 两个桩分别跳到 __got 槽。
        {
            const ulong 桩零地址 = 桩节.地址;
            const int 位移 = 读i32(字节, 桩节.文件偏移 + 2);
            断言(桩零地址 + 6 + cast(long)位移 == 得到节.地址,
                "Mach-O x86_64：桩 0 指向 __got 槽 0");
            const ulong 桩一地址 = 桩节.地址 + 6;
            const int 位移二 = 读i32(字节, 桩节.文件偏移 + 8);
            断言(桩一地址 + 6 + cast(long)位移二 == 得到节.地址 + 8,
                "Mach-O x86_64：桩 1 指向 __got 槽 1");
        }
        // 绑定流完整描述两个导入与 __got 槽偏移。
        {
            const 绑定项[] 绑定 = 解析绑定流(字节, 摘要.绑定偏移, 摘要.绑定大小);
            断言(绑定.length == 2, "Mach-O x86_64：绑定流两条记录");
            if (绑定.length == 2)
            {
                断言(绑定[0].符号 == "_puts" && 绑定[0].序号 == 1 &&
                    绑定[0].段索引 == 2 && 绑定[0].类型 == 1 &&
                    绑定[0].段偏移 == 得到节.地址 - 数据段.虚拟地址,
                    "Mach-O 绑定流：_puts 绑定 __got 槽 0");
                断言(绑定[1].符号 == "_exit" && 绑定[1].序号 == 1 &&
                    绑定[1].段索引 == 2 && 绑定[1].类型 == 1 &&
                    绑定[1].段偏移 == 得到节.地址 - 数据段.虚拟地址 + 8,
                    "Mach-O 绑定流：_exit 绑定 __got 槽 1");
            }
        }
    }

    // Mach-O ARM64：验证 ad-hoc 代码签名。
    {
        auto 材料 = 构造MachO材料(架构类型.aarch64);
        auto 字节 = 写出MachO(材料);
        auto 结果 = 校验MachO(字节, true);
        断言(结果.通过(), "Mach-O arm64：校验问题集为空（含签名页哈希）");
        断言(结果.CPU类型 == MachO常量.CPU_ARM64 &&
            结果.文件类型 == MachO常量.文件类型可执行,
            "Mach-O arm64：CPU 与文件类型");
        断言(结果.存在代码签名 && 结果.存在代码目录,
            "Mach-O arm64：存在 LC_CODE_SIGNATURE 与 CodeDirectory");
        断言(结果.签名哈希匹配, "Mach-O arm64：签名页面哈希匹配");
        断言(结果.代码签名标识符.length > 0, "Mach-O arm64：签名标识符非空");
        断言(结果.签名哈希类型 == 2 && 结果.签名哈希长度 == 32,
            "Mach-O arm64：签名使用 SHA-256");
        断言(结果.签名页大小指数 == 14 && 结果.签名页大小 == 0x4000,
            "Mach-O arm64：签名页大小 16 KiB");
        断言(结果.签名代码限制 == 结果.代码签名偏移,
            "Mach-O arm64：codeLimit 等于签名偏移");
        const ulong 应有页数 =
            (结果.签名代码限制 + 结果.签名页大小 - 1) / 结果.签名页大小;
        断言(结果.签名代码页数 == 应有页数, "Mach-O arm64：代码槽数与 codeLimit 一致");

        MachO段 文本段;
        MachO段 数据段;
        断言(找MachO段(结果, "__TEXT", 文本段) && 找MachO段(结果, "__DATA", 数据段),
            "Mach-O arm64：__TEXT 与 __DATA");
        MachO节 代码节;
        MachO节 桩节;
        MachO节 数据节;
        MachO节 得到节;
        断言(找MachO节(文本段, "__text", 代码节) &&
            找MachO节(文本段, "__stubs", 桩节) &&
            找MachO节(数据段, "__data", 数据节) &&
            找MachO节(数据段, "__got", 得到节),
            "Mach-O arm64：__text/__stubs/__data/__got 节");

        const 命令摘要 摘要 = 解析MachO命令(字节, 结果);
        断言(摘要.有动态信息 && 摘要.绑定大小 > 0 &&
            摘要.有构建版本 && 摘要.库名.length == 1 &&
            摘要.库名[0] == "/usr/lib/libSystem.B.dylib",
            "Mach-O arm64：装载命令");
        断言(摘要.有代码签名 && 摘要.签名偏移 == 结果.代码签名偏移 &&
            摘要.签名大小 == 结果.代码签名大小,
            "Mach-O arm64：LC_CODE_SIGNATURE 范围一致");
        断言(结果.存在MAIN入口 &&
            结果.MAIN入口偏移 == 代码节.文件偏移 + 材料.入口偏移,
            "Mach-O arm64：LC_MAIN 入口偏移");

        const ulong 数据虚拟 = 数据段.虚拟地址;
        const ulong 代码文件 = 代码节.文件偏移;
        const ulong 代码虚拟 = 代码节.地址;
        断言(读u64(字节, 代码文件 + 8) == 数据虚拟 + 测试文本偏移(材料, 0),
            "Mach-O arm64：绝对文本回填");
        断言(读u64(字节, 代码文件 + 24) == 数据虚拟 + 测试全局偏移(材料, 0),
            "Mach-O arm64：绝对全局回填");
        断言(读u64(字节, 数据节.文件偏移 + 测试全局偏移(材料, 1)) == 数据虚拟 + 8,
            "Mach-O arm64：数据修正回填");
        断言(读u64(字节, 代码文件 + 56) == 得到节.地址 + 8,
            "Mach-O arm64：导入槽绝对64位回填");

        // 代码里的 ADRP+LDR 装载修正指向 __got 槽 0。
        {
            const uint adrp = 读u32(字节, 代码文件 + 40);
            const uint ldr = 读u32(字节, 代码文件 + 44);
            断言((adrp & 0x1Fu) == 16 && (ldr & 0x1Fu) == 16 &&
                ((ldr >> 5) & 0x1Fu) == 16,
                "Mach-O arm64：LDR 寄存器保持 x16");
            const ulong 槽地址 = 解码ADRP装载(adrp, ldr, 代码虚拟 + 40);
            断言(槽地址 == 得到节.地址, "Mach-O arm64：ADRP+LDR 指向 __got 槽 0");
        }
        // 桩为 ADRP+LDR+BR，指向 __got 槽 0/1。
        {
            const ulong 桩零地址 = 桩节.地址;
            const uint 桩零adrp = 读u32(字节, 桩节.文件偏移);
            const uint 桩零ldr = 读u32(字节, 桩节.文件偏移 + 4);
            断言(读u32(字节, 桩节.文件偏移 + 8) == 0xD61F0200,
                "Mach-O arm64：桩以 br x16 结束");
            断言(解码ADRP装载(桩零adrp, 桩零ldr, 桩零地址) == 得到节.地址,
                "Mach-O arm64：桩 0 指向 __got 槽 0");
            const ulong 桩一地址 = 桩节.地址 + 12;
            const uint 桩一adrp = 读u32(字节, 桩节.文件偏移 + 12);
            const uint 桩一ldr = 读u32(字节, 桩节.文件偏移 + 16);
            断言(解码ADRP装载(桩一adrp, 桩一ldr, 桩一地址) == 得到节.地址 + 8,
                "Mach-O arm64：桩 1 指向 __got 槽 1");
        }
        // 绑定流同样完整。
        {
            const 绑定项[] 绑定 = 解析绑定流(字节, 摘要.绑定偏移, 摘要.绑定大小);
            断言(绑定.length == 2, "Mach-O arm64：绑定流两条记录");
            if (绑定.length == 2)
            {
                断言(绑定[0].符号 == "_puts" && 绑定[0].段索引 == 2 &&
                    绑定[0].段偏移 == 得到节.地址 - 数据段.虚拟地址,
                    "Mach-O arm64 绑定流：_puts -> __got 槽 0");
                断言(绑定[1].符号 == "_exit" && 绑定[1].段偏移 ==
                    得到节.地址 - 数据段.虚拟地址 + 8,
                    "Mach-O arm64 绑定流：_exit -> __got 槽 1");
            }
        }
    }
}
