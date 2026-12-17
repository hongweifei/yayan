module 测试.套件.映像格式实现.PE;

import 测试.格式校验;
import 测试.支持 : 断言;
import 公共.目标模型 : 架构类型;
import 后端.接口.映像材料;
import 后端.格式.PE : 写出PE;
import 测试.套件.映像格式实现.夹具;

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


void 测试PE()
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
