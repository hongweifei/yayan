module 后端.格式.ELF实现.入口桩;

import 公共.目标模型 : 架构类型, 系统类型;
import 后端.接口.映像材料;
import 后端.格式.公共.字节缓冲;

/// 判断该材料是否按裸机方式生成入口桩与镜像布局。
bool 是裸机系统(const ref 映像材料 材料)
{
    return 材料.裸机 || 材料.系统 == 系统类型.baremetal;
}

/// x86_64 裸机启用 x87/SSE 后设置栈并调用入口；AArch64 裸机设置 sp 后调用入口。
ulong 入口桩长度(const ref 映像材料 材料)
{
    if (材料.架构 == 架构类型.x86_64)
        return 是裸机系统(材料) ? 48 : 32;
    return 28;
}

/// 生成入口桩字节；Linux 入口桩从内核入口栈取参数并退出，裸机入口桩设置栈顶。
ubyte[] 生成入口桩(const ref 映像材料 材料, ulong 基址, ulong 桩偏移,
    ulong 入口地址, ulong 栈顶地址)
{
    字节缓冲 桩;
    if (是裸机系统(材料))
    {
        if (材料.架构 == 架构类型.x86_64)
        {
            // Limine 进入 64 位模式时 CR4.OSFXSR 可能未置位：先启用 x87+SSE 并清 EM/TS。
            桩.写u8(0xFA); // cli
            桩.写u8(0x0F); 桩.写u8(0x20); 桩.写u8(0xC0); // mov rax, cr0
            桩.写u8(0x48); 桩.写u8(0x25); 桩.写u8(0xF3); 桩.写u8(0xFF);
            桩.写u8(0xFF); 桩.写u8(0xFF); // and rax, ~(EM|TS)
            桩.写u8(0x48); 桩.写u8(0x83); 桩.写u8(0xC8); 桩.写u8(0x02); // or rax, MP
            桩.写u8(0x0F); 桩.写u8(0x22); 桩.写u8(0xC0); // mov cr0, rax
            桩.写u8(0x0F); 桩.写u8(0x20); 桩.写u8(0xE0); // mov rax, cr4
            桩.写u8(0x48); 桩.写u8(0x0D); 桩.写u8(0x00); 桩.写u8(0x06);
            桩.写u8(0x00); 桩.写u8(0x00); // or rax, OSFXSR | OSXMMEXCPT
            桩.写u8(0x0F); 桩.写u8(0x22); 桩.写u8(0xE0); // mov cr4, rax
            桩.写u8(0xDB); 桩.写u8(0xE3); // fninit
            桩.写u8(0x48);
            桩.写u8(0xBC);
            桩.写u64(栈顶地址); // mov rsp, imm64
            桩.写u8(0xE8);
            写入相对32(桩, 基址 + 桩偏移 + 桩.数据.length + 4, 入口地址);
            桩.写u8(0xEB);
            桩.写u8(0xFE); // jmp $
        }
        else
        {
            foreach (i; 0 .. 4)
            {
                const uint 片段 = cast(uint)((栈顶地址 >> (16 * i)) & 0xFFFF);
                const uint 基码 = i == 0 ? 0xD2800000u : (0xF2800000u | (cast(uint)i << 21));
                桩.写u32(基码 | (片段 << 5) | 16); // MOVZ/MOVK X16
            }
            桩.写u32(0x9100021F); // mov sp, x16
            写入分支(桩, 基址 + 桩偏移 + 桩.数据.length, 入口地址);
            桩.写u32(0x14000000); // b .
        }
        return 桩.数据;
    }

    if (材料.架构 == 架构类型.x86_64)
    {
        // Linux x86_64 内核入口：rsp -> argc, argv, envp。
        桩.写u8(0x48); 桩.写u8(0x8B); 桩.写u8(0x3C); 桩.写u8(0x24); // mov rdi, [rsp]
        桩.写u8(0x48); 桩.写u8(0x8D); 桩.写u8(0x74); 桩.写u8(0x24); 桩.写u8(0x08); // lea rsi, [rsp+8]
        桩.写u8(0x48); 桩.写u8(0x8D); 桩.写u8(0x54); 桩.写u8(0xFE); 桩.写u8(0x08); // lea rdx, [rsi+rdi*8+8]
        桩.写u8(0x48); 桩.写u8(0x83); 桩.写u8(0xE4); 桩.写u8(0xF0); // and rsp, -16
        桩.写u8(0xE8);
        写入相对32(桩, 基址 + 桩偏移 + 桩.数据.length + 4, 入口地址);
        桩.写u8(0x89); 桩.写u8(0xC7); // mov edi, eax
        桩.写u8(0xB8); 桩.写u32(60); // mov eax, 60
        桩.写u8(0x0F); 桩.写u8(0x05); // syscall
    }
    else
    {
        // Linux AArch64：sp -> argc, argv, envp；x0/x1/x2 传入，结束后 x8=93 退出。
        桩.写u32(0xF94003E0); // ldr x0, [sp]
        桩.写u32(0x910023E1); // add x1, sp, #8
        桩.写u32(0x8B000C22); // add x2, x1, x0, lsl #3
        桩.写u32(0x91002042); // add x2, x2, #8
        写入分支(桩, 基址 + 桩偏移 + 桩.数据.length, 入口地址);
        桩.写u32(0xD2800BA8); // mov x8, #93
        桩.写u32(0xD4000001); // svc #0
    }
    return 桩.数据;
}

private void 写入相对32(ref 字节缓冲 桩, ulong 下条指令地址, ulong 目标地址)
{
    const long 差值 = cast(long)(目标地址 - 下条指令地址);
    if (差值 < cast(long)int.min || 差值 > cast(long)int.max)
        throw new Exception("ELF 入口桩：相对调用位移超出范围。");
    桩.写u32(cast(uint)cast(int)差值);
}

private void 写入分支(ref 字节缓冲 桩, ulong 指令地址, ulong 目标地址)
{
    const long 差值 = cast(long)(目标地址 - 指令地址);
    if ((差值 & 3) != 0 || 差值 < -(1L << 27) || 差值 > (1L << 27) - 4)
        throw new Exception("ELF 入口桩：AArch64 分支位移超出范围。");
    const uint 立即数 = cast(uint)((差值 >> 2) & 0x03FFFFFF);
    桩.写u32(0x94000000 | 立即数);
}
