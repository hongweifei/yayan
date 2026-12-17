module 后端.公共.目标校验;

import 公共.目标模型 : 架构类型, 系统类型, 格式类型;

/// 校验架构、系统与可执行格式的组合是否受后端支持。
///
/// 错误文字按架构分别保持与现有后端入口一致，供生成映像函数直接沿用。
void 校验目标(架构类型 架构, 系统类型 系统, 格式类型 格式)
{
    switch (架构)
    {
    case 架构类型.x86_64:
        switch (系统)
        {
        case 系统类型.windows:
            if (格式 != 格式类型.PE32Plus)
                throw new Exception("x86_64 后端：Windows 系统只支持 PE32+ 格式。");
            return;
        case 系统类型.linux:
            if (格式 != 格式类型.ELF64)
                throw new Exception("x86_64 后端：Linux 系统只支持 ELF64 格式。");
            return;
        case 系统类型.macos:
            if (格式 != 格式类型.MachO64)
                throw new Exception("x86_64 后端：macOS 系统只支持 Mach-O 64 格式。");
            return;
        case 系统类型.baremetal:
            if (格式 != 格式类型.ELF64)
                throw new Exception("x86_64 后端：裸机系统只支持 ELF64 格式。");
            return;
        default:
            throw new Exception("x86_64 后端：未知系统类型。");
        }
    case 架构类型.aarch64:
        switch (系统)
        {
        case 系统类型.windows:
            if (格式 != 格式类型.PE32Plus)
                throw new Exception("AArch64 后端：Windows 系统只支持 PE32Plus 格式。");
            return;
        case 系统类型.linux:
            if (格式 != 格式类型.ELF64)
                throw new Exception("AArch64 后端：Linux 系统只支持 ELF64 格式。");
            return;
        case 系统类型.macos:
            if (格式 != 格式类型.MachO64)
                throw new Exception("AArch64 后端：macOS 系统只支持 MachO64 格式。");
            return;
        case 系统类型.baremetal:
            if (格式 != 格式类型.ELF64)
                throw new Exception("AArch64 后端：裸机系统只支持 ELF64 格式。");
            return;
        default:
            throw new Exception("AArch64 后端：不支持的系统类型。");
        }
    default:
        throw new Exception("后端目标校验：未知架构类型。");
    }
}
