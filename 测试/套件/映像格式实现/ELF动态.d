module 测试.套件.映像格式实现.ELF动态;

import 测试.格式校验;
import 测试.支持 : 断言;
import 公共.目标模型 : 架构类型;
import 后端.接口.映像材料;
import 后端.格式.ELF : 写出ELF;
import 测试.套件.映像格式实现.夹具;
import 测试.套件.映像格式实现.ELF公共;

void 测试ELF动态()
{
    // Linux x86_64 动态导入。
    {
        auto 材料 = 构造ELF动态材料(架构类型.x86_64);
        auto 字节 = 写出ELF(材料);
        auto 结果 = 校验ELF(字节);
        断言(结果.通过(), "ELF 动态 x86_64：校验问题集为空");
        断言(结果.文件类型 == 2 && 结果.机器类型 == ELF机器类型.x86_64,
            "ELF 动态 x86_64：ET_EXEC 与机器类型 62");
        断言(结果.是动态 && 结果.存在PT_PHDR && 结果.存在PT_INTERP &&
            结果.存在PT_DYNAMIC, "ELF 动态 x86_64：动态标记与 PT 程序头");
        断言(结果.程序头表.length == 6, "ELF 动态 x86_64：六个程序头");
        断言(结果.存在PT_GNU_STACK && !结果.栈可执行,
            "ELF 动态 x86_64：PT_GNU_STACK 不可执行");
        断言(结果.动态链接器 == "/lib64/ld-linux-x86-64.so.2",
            "ELF 动态 x86_64：动态链接器路径");
        断言(结果.动态库.length == 2 &&
            结果.动态库[0] == "libm.so.6" && 结果.动态库[1] == "libc.so.6",
            "ELF 动态 x86_64：DT_NEEDED 去重顺序与默认 libc.so.6");
        断言(结果.动态导入符号.length == 4 &&
            结果.动态导入符号[0] == "sin" &&
            结果.动态导入符号[1] == "putchar" &&
            结果.动态导入符号[2] == "cos" &&
            结果.动态导入符号[3] == "printf",
            "ELF 动态 x86_64：dynsym 导入符号顺序");
        断言(结果.GLOB_DAT目标地址.length == 4 && 结果.重定位数量 == 4 &&
            结果.重定位类型 == 6, "ELF 动态 x86_64：GLOB_DAT 重定位数量与类型");
        断言(结果.哈希桶数 == 5 && 结果.哈希链数 == 5 && 结果.有DT_DEBUG,
            "ELF 动态 x86_64：SysV 哈希与 DT_DEBUG");
        断言(结果.动态段大小 == 12 * 16, "ELF 动态 x86_64：.dynamic 项数");

        ELF程序头 可执行段;
        ELF程序头 数据段;
        断言(找ELF段(结果, true, 可执行段) && 找ELF段(结果, false, 数据段),
            "ELF 动态 x86_64：可执行段与可写段");
        const ulong 基址 = 材料.装载基址;
        const ulong 桩偏移 = 结果.入口地址 - 基址;
        const ulong 代码偏移 = 测试对齐向上(桩偏移 + 32, 16);
        const ulong PLT偏移 = 测试对齐向上(代码偏移 + 材料.代码.length, 16);
        const ulong 代码虚拟 = 基址 + 代码偏移;
        const ulong PLT虚拟 = 基址 + PLT偏移;
        const ulong 数据虚拟 = 数据段.虚拟地址;
        const ulong 数据文件 = 数据段.文件偏移;
        const ulong 文本长度 = 文本字节数("你好");

        断言(桩偏移 >= 400, "ELF 动态 x86_64：入口桩位于解释器之后");
        断言(读u64(字节, 数据文件) == 文本长度 &&
            字节等于(字节, 数据文件 + 8, "你好") &&
            字节[cast(size_t)(数据文件 + 8 + 文本长度)] == 0,
            "ELF 动态 x86_64：文本对象布局");
        断言(读u64(字节, 数据文件 + 测试全局偏移(材料, 1)) == 数据虚拟 + 8,
            "ELF 动态 x86_64：数据修正回填");

        foreach (i; 0 .. 结果.GLOB_DAT目标地址.length)
        {
            const ulong 槽地址 = 结果.GLOB_DAT目标地址[i];
            断言((槽地址 & 7) == 0, "ELF 动态 x86_64：GOT 槽 8 字节对齐");
            断言(槽地址 >= 数据虚拟 && 槽地址 < 数据虚拟 + 数据段.文件大小,
                "ELF 动态 x86_64：GOT 槽位于 RW 数据段");
            if (i == 0)
                断言(槽地址 == 数据虚拟 + 32, "ELF 动态 x86_64：GOT 位于用户数据之后");
            else
                断言(槽地址 == 结果.GLOB_DAT目标地址[i - 1] + 8,
                    "ELF 动态 x86_64：GOT 槽连续排列");
            ulong 槽文件偏移;
            断言(映射ELF偏移(结果, 槽地址, 8, 槽文件偏移) &&
                读u64(字节, 槽文件偏移) == 0,
                "ELF 动态 x86_64：GOT 槽初始为零且文件可读");
        }

        断言(字节[cast(size_t)代码偏移] == 0xC3 &&
            字节[cast(size_t)(代码偏移 + 74)] == 0xC3,
            "ELF 动态 x86_64：代码字节未被 PLT 改动");
        断言(读u64(字节, 代码偏移 + 10) == 数据虚拟 + 测试文本偏移(材料, 0),
            "ELF 动态 x86_64：绝对文本地址");
        断言(读u64(字节, 代码偏移 + 34) == 数据虚拟 + 测试全局偏移(材料, 0),
            "ELF 动态 x86_64：绝对全局地址");
        {
            const int 位移 = 读i32(字节, 代码偏移 + 25);
            断言(代码虚拟 + 29 + cast(long)位移 == PLT虚拟,
                "ELF 动态 x86_64：外部导入 0 调用指向 PLT 0");
            const int 位移二 = 读i32(字节, 代码偏移 + 58);
            断言(代码虚拟 + 62 + cast(long)位移二 == PLT虚拟 + 16,
                "ELF 动态 x86_64：外部导入 1 调用指向 PLT 1");
            const int 槽位移 = 读i32(字节, 代码偏移 + 50);
            断言(代码虚拟 + 54 + cast(long)槽位移 == 结果.GLOB_DAT目标地址[0],
                "ELF 动态 x86_64：导入槽相对 32 位指向 GOT 0");
        }
        断言(读u64(字节, 代码偏移 + 66) == 结果.GLOB_DAT目标地址[2],
            "ELF 动态 x86_64：导入槽绝对 64 位回填 GOT 2");

        // PLT 桩：jmp qword ptr [rip+disp32] 指向各自 GOT 槽，其余为 NOP。
        ulong PLT文件偏移;
        断言(映射ELF偏移(结果, PLT虚拟, 16, PLT文件偏移) && PLT文件偏移 == PLT偏移,
            "ELF 动态 x86_64：PLT 位于代码后的 RX 段");
        if (PLT文件偏移 != 0)
        {
            bool 对齐填充正确 = true;
            foreach (k; 6 .. 16)
                if (字节[cast(size_t)(PLT文件偏移 + k)] != 0x90)
                    对齐填充正确 = false;
            断言(字节[cast(size_t)PLT文件偏移] == 0xFF &&
                字节[cast(size_t)(PLT文件偏移 + 1)] == 0x25,
                "ELF 动态 x86_64：PLT 0 使用 jmp [rip+disp32]");
            const int 位移 = 读i32(字节, PLT文件偏移 + 2);
            断言(PLT虚拟 + 6 + cast(long)位移 == 结果.GLOB_DAT目标地址[0],
                "ELF 动态 x86_64：PLT 0 指向 GOT 0");
            断言(对齐填充正确, "ELF 动态 x86_64：PLT 项 16 字节 NOP 对齐");
            const int 位移一 = 读i32(字节, PLT文件偏移 + 18);
            断言(字节[cast(size_t)(PLT文件偏移 + 16)] == 0xFF &&
                字节[cast(size_t)(PLT文件偏移 + 17)] == 0x25 &&
                PLT虚拟 + 22 + cast(long)位移一 == 结果.GLOB_DAT目标地址[1],
                "ELF 动态 x86_64：PLT 1 指向 GOT 1");
        }
    }

    // Linux AArch64 动态导入。
    {
        auto 材料 = 构造ELF动态材料(架构类型.aarch64);
        auto 字节 = 写出ELF(材料);
        auto 结果 = 校验ELF(字节);
        断言(结果.通过(), "ELF 动态 aarch64：校验问题集为空");
        断言(结果.文件类型 == 2 && 结果.机器类型 == ELF机器类型.aarch64,
            "ELF 动态 aarch64：ET_EXEC 与机器类型 183");
        断言(结果.是动态 && 结果.存在PT_PHDR && 结果.程序头表.length == 6,
            "ELF 动态 aarch64：动态标记与六个程序头");
        断言(结果.动态链接器 == "/lib/ld-linux-aarch64.so.1",
            "ELF 动态 aarch64：动态链接器路径");
        断言(结果.动态库.length == 2 &&
            结果.动态库[0] == "libm.so.6" && 结果.动态库[1] == "libc.so.6",
            "ELF 动态 aarch64：DT_NEEDED 去重顺序与默认 libc.so.6");
        断言(结果.动态导入符号.length == 4 &&
            结果.动态导入符号[0] == "sin" &&
            结果.动态导入符号[1] == "putchar" &&
            结果.动态导入符号[2] == "cos" &&
            结果.动态导入符号[3] == "printf",
            "ELF 动态 aarch64：dynsym 导入符号顺序");
        断言(结果.GLOB_DAT目标地址.length == 4 && 结果.重定位数量 == 4 &&
            结果.重定位类型 == 1025,
            "ELF 动态 aarch64：GLOB_DAT 重定位数量与类型");
        断言(结果.哈希桶数 == 5 && 结果.哈希链数 == 5 && 结果.有DT_DEBUG,
            "ELF 动态 aarch64：SysV 哈希与 DT_DEBUG");

        ELF程序头 可执行段;
        ELF程序头 数据段;
        断言(找ELF段(结果, true, 可执行段) && 找ELF段(结果, false, 数据段),
            "ELF 动态 aarch64：可执行段与可写段");
        const ulong 基址 = 材料.装载基址;
        const ulong 桩偏移 = 结果.入口地址 - 基址;
        const ulong 代码偏移 = 测试对齐向上(桩偏移 + 28, 16);
        const ulong PLT偏移 = 测试对齐向上(代码偏移 + 材料.代码.length, 16);
        const ulong 代码虚拟 = 基址 + 代码偏移;
        const ulong PLT虚拟 = 基址 + PLT偏移;
        const ulong 数据虚拟 = 数据段.虚拟地址;
        const ulong 数据文件 = 数据段.文件偏移;

        断言(读u64(字节, 代码偏移 + 8) == 数据虚拟 + 测试文本偏移(材料, 0),
            "ELF 动态 aarch64：绝对文本地址");
        断言(读u64(字节, 代码偏移 + 24) == 数据虚拟 + 测试全局偏移(材料, 0),
            "ELF 动态 aarch64：绝对全局地址");
        断言(读u64(字节, 数据文件 + 测试全局偏移(材料, 1)) == 数据虚拟 + 8,
            "ELF 动态 aarch64：数据修正回填");
        断言(读u64(字节, 代码偏移 + 56) == PLT虚拟 + 16,
            "ELF 动态 aarch64：外部导入 1 回填 PLT 1");
        断言(读u64(字节, 代码偏移 + 64) == 结果.GLOB_DAT目标地址[2],
            "ELF 动态 aarch64：导入槽绝对 64 位回填 GOT 2");

        foreach (i; 0 .. 结果.GLOB_DAT目标地址.length)
        {
            const ulong 槽地址 = 结果.GLOB_DAT目标地址[i];
            断言((槽地址 & 7) == 0, "ELF 动态 aarch64：GOT 槽 8 字节对齐");
            断言(槽地址 >= 数据虚拟 && 槽地址 < 数据虚拟 + 数据段.文件大小,
                "ELF 动态 aarch64：GOT 槽位于 RW 数据段");
            if (i == 0)
                断言(槽地址 == 数据虚拟 + 32, "ELF 动态 aarch64：GOT 位于用户数据之后");
            else
                断言(槽地址 == 结果.GLOB_DAT目标地址[i - 1] + 8,
                    "ELF 动态 aarch64：GOT 槽连续排列");
            ulong 槽文件偏移;
            断言(映射ELF偏移(结果, 槽地址, 8, 槽文件偏移) &&
                读u64(字节, 槽文件偏移) == 0,
                "ELF 动态 aarch64：GOT 槽初始为零且文件可读");
        }

        {
            const uint adrp = 读u32(字节, 代码偏移 + 40);
            const uint ldr = 读u32(字节, 代码偏移 + 44);
            断言((adrp & 0x9F000000u) == 0x90000000u && (adrp & 0x1Fu) == 16 &&
                (ldr & 0xFFC00000u) == 0xF9400000u &&
                (ldr & 0x1Fu) == 16 && ((ldr >> 5) & 0x1Fu) == 16,
                "ELF 动态 aarch64：导入槽装载保持 ADRP/LDR 占位形式");
            断言(解码ADRP装载(adrp, ldr, 代码虚拟 + 40) == 结果.GLOB_DAT目标地址[0],
                "ELF 动态 aarch64：导入槽装载指向 GOT 0");
        }
        断言(读u32(字节, 代码偏移 + 72) == 0xD65F03C0,
            "ELF 动态 aarch64：代码末尾 ret 未被 PLT 改动");

        ulong PLT文件偏移;
        断言(映射ELF偏移(结果, PLT虚拟, 16, PLT文件偏移) && PLT文件偏移 == PLT偏移,
            "ELF 动态 aarch64：PLT 位于代码后的 RX 段");
        if (PLT文件偏移 != 0)
        {
            const uint 桩零adrp = 读u32(字节, PLT文件偏移);
            const uint 桩零ldr = 读u32(字节, PLT文件偏移 + 4);
            断言((桩零adrp & 0x1Fu) == 16 && (桩零ldr & 0x1Fu) == 16,
                "ELF 动态 aarch64：PLT 0 装载 x16");
            断言(解码ADRP装载(桩零adrp, 桩零ldr, PLT虚拟) == 结果.GLOB_DAT目标地址[0],
                "ELF 动态 aarch64：PLT 0 指向 GOT 0");
            断言(读u32(字节, PLT文件偏移 + 8) == 0xD61F0200 &&
                读u32(字节, PLT文件偏移 + 12) == 0xD503201F,
                "ELF 动态 aarch64：PLT 指令 BR x16 + NOP");
            const uint 桩一adrp = 读u32(字节, PLT文件偏移 + 16);
            const uint 桩一ldr = 读u32(字节, PLT文件偏移 + 20);
            断言(解码ADRP装载(桩一adrp, 桩一ldr, PLT虚拟 + 16) == 结果.GLOB_DAT目标地址[1] &&
                读u32(字节, PLT文件偏移 + 24) == 0xD61F0200 &&
                读u32(字节, PLT文件偏移 + 28) == 0xD503201F,
                "ELF 动态 aarch64：PLT 1 指向 GOT 1");
        }
    }
}
