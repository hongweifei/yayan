module 测试.套件.映像格式实现.MachO;

import 测试.格式校验;
import 测试.支持 : 断言;
import 公共.目标模型 : 架构类型;
import 后端.接口.映像材料;
import 后端.格式.MachO : 写出MachO;
import 测试.套件.映像格式实现.夹具;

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


void 测试MachO()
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
