module 后端.公共.目标校验;

import 公共.目标模型 : 架构类型, 系统类型, 格式类型;

/// 一组受支持的架构、系统与可执行格式组合。
struct 目标组合
{
    架构类型 架构;
    系统类型 系统;
    格式类型 格式;
    bool 裸机;
}

/// 原生编译后端面向用户编译目标的全部支持组合，共七个可解析目标。
///
/// 该表是原生目标矩阵的唯一来源：架构后端的目标校验与编译后端的能力检查都从这里派生。
const(目标组合)[] 原生支持组合()
{
    static immutable 目标组合[] 组合 = [
        目标组合(架构类型.x86_64, 系统类型.windows, 格式类型.PE32Plus, false),
        目标组合(架构类型.x86_64, 系统类型.linux, 格式类型.ELF64, false),
        目标组合(架构类型.x86_64, 系统类型.macos, 格式类型.MachO64, false),
        目标组合(架构类型.x86_64, 系统类型.baremetal, 格式类型.ELF64, true),
        目标组合(架构类型.aarch64, 系统类型.windows, 格式类型.PE32Plus, false),
        目标组合(架构类型.aarch64, 系统类型.linux, 格式类型.ELF64, false),
        目标组合(架构类型.aarch64, 系统类型.macos, 格式类型.MachO64, false),
    ];
    return 组合;
}

/// 架构后端可直接生成映像材料的底层组合。
///
/// 在编译目标组合之外，AArch64 架构后端还支持裸机 ELF64 材料生成；该组合不暴露为
/// 可解析的编译目标，也不进入编译后端能力矩阵。
const(目标组合)[] 原生材料组合()
{
    static immutable 目标组合[] 额外 = [
        目标组合(架构类型.aarch64, 系统类型.baremetal, 格式类型.ELF64, true),
    ];
    return 原生支持组合() ~ 额外;
}

private string 架构显示名(架构类型 架构)
{
    switch (架构)
    {
        case 架构类型.x86_64: return "x86_64";
        case 架构类型.aarch64: return "AArch64";
        default: throw new Exception("后端目标校验：未知架构类型。");
    }
}

private string 系统显示名(系统类型 系统)
{
    switch (系统)
    {
        case 系统类型.windows: return "Windows";
        case 系统类型.linux: return "Linux";
        case 系统类型.macos: return "macOS";
        case 系统类型.baremetal: return "裸机";
        default: throw new Exception("后端目标校验：未知系统类型。");
    }
}

private string 格式显示名(格式类型 格式)
{
    switch (格式)
    {
        case 格式类型.PE32Plus: return "PE32+";
        case 格式类型.ELF64: return "ELF64";
        case 格式类型.MachO64: return "Mach-O 64";
        default: throw new Exception("后端目标校验：未知可执行文件格式。");
    }
}

/// 校验架构、系统与可执行格式的组合是否受原生后端支持。
///
/// 支持矩阵来自 原生材料组合；错误文字按架构与系统给出实际允许的格式。
void 校验目标(架构类型 架构, 系统类型 系统, 格式类型 格式)
{
    foreach (ref 组合; 原生材料组合())
    {
        if (组合.架构 == 架构 && 组合.系统 == 系统 && 组合.格式 == 格式)
            return;
    }

    const 架构名 = 架构显示名(架构);
    string[] 允许格式;
    foreach (ref 组合; 原生材料组合())
    {
        if (组合.架构 == 架构 && 组合.系统 == 系统)
            允许格式 ~= 格式显示名(组合.格式);
    }
    if (允许格式.length == 0)
    {
        bool 已知系统 = false;
        foreach (系统候选; [
            系统类型.windows, 系统类型.linux, 系统类型.macos, 系统类型.baremetal,
        ])
        {
            if (系统候选 == 系统)
                已知系统 = true;
        }
        if (!已知系统)
            throw new Exception(架构名 ~ " 后端：未知系统类型。");
        throw new Exception(架构名 ~ " 后端：不支持的系统类型。");
    }
    throw new Exception(架构名 ~ " 后端：" ~ 系统显示名(系统) ~ " 系统只支持 " ~
        允许格式[0] ~ " 格式。");
}
