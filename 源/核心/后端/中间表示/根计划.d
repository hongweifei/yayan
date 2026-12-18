module 后端.中间表示.根计划;

import std.conv : to;

import 后端.中间表示.基础 : 槽位号, 无槽位, 无函数, 槽位类别;
import 后端.中间表示.指令 : 指令, 操作码, 取操作码模式;
import 后端.中间表示.模块 : 中间模块, 中间函数, 函数模式, 链接状态;
import 后端.中间表示.分析.控制流 : 构建控制流图;
import 后端.中间表示.分析.根活性 : 根活性结果, 分析根活性;
import 后端.中间表示.优化.工具 : 同步指令映射;

private string 调用目标键(const ref 中间模块 模块, const ref 指令 条)
{
    if (条.操作 != 操作码.调用原始)
        return "";
    if (条.目标函数索引 != 无函数 && 条.目标函数索引 < 模块.函数表.length)
        return 模块.函数表[条.目标函数索引].函数键;
    return 条.未链接函数键;
}

/// 调用类操作码始终视为副作用与回收安全点候选，包括普通“调用原始”。
/// 错误检查、错误取值、清理与原始内存释放等运行库调用都落在这一类，
/// 不得因结果槽位未使用或函数键未知而排除。
private bool 是调用类操作码(操作码 操作)
{
    switch (操作)
    {
        case 操作码.调用原始:
        case 操作码.调用值:
        case 操作码.调用外部:
        case 操作码.系统调用:
            return true;
        default:
            return false;
    }
}

/// 判断指令是否为运行库根帧管理调用（根帧进入、根帧离开或注册全局）。
/// 根帧管理只维护根帧元数据，不触发 GC；安全点规划仅跳过这些调用，
/// 其余普通原始调用（含错误检查与清理）保持为回收安全点。
private bool 是根帧管理调用(const ref 中间模块 模块, const ref 指令 条)
{
    if (条.操作 != 操作码.调用原始)
        return false;
    const string 键 = 调用目标键(模块, 条);
    if (键 == "运行库·根帧进入" || 键 == "运行库·根帧离开" ||
        键 == "运行库·注册全局")
        return true;
    if (条.目标函数索引 == 无函数)
        return false;
    const ref 钩子 = 模块.运行库钩子;
    return 条.目标函数索引 == 钩子.根帧进入 ||
        条.目标函数索引 == 钩子.根帧离开 ||
        条.目标函数索引 == 钩子.注册全局;
}

/// 判断指令在根帧协议下是否为需要写入活跃位图的回收安全点：
/// 指令可能触发回收、位于根序言前缀之后且不是根帧管理调用。
bool 是根回收安全点(const ref 中间模块 模块, const ref 中间函数 函数,
    size_t 指令索引)
{
    if (指令索引 >= 函数.指令表.length ||
        指令索引 < cast(size_t) 函数.根序言长度)
        return false;
    const ref 条 = 函数.指令表[指令索引];
    if (!取操作码模式(条.操作).可能触发回收 && !是调用类操作码(条.操作))
        return false;
    return !是根帧管理调用(模块, 条);
}

private struct 根帧协议
{
    bool 存在;
    uint[] 位图槽;
}

private 根帧协议 查找根帧协议(const ref 中间模块 模块, const ref 中间函数 函数)
{
    根帧协议 协议;
    const size_t 序言长 = 函数.根序言长度;
    if (序言长 > 函数.指令表.length)
        throw new Exception("根计划：函数“" ~ 函数.函数键 ~ "”的根序言长度 " ~
            to!string(函数.根序言长度) ~ " 超过指令表长度。");
    uint 进入索引 = uint.max;
    foreach (i; 0 .. 序言长)
    {
        const ref 条 = 函数.指令表[i];
        if (条.操作 != 操作码.调用原始 ||
            调用目标键(模块, 条) != "运行库·根帧进入")
            continue;
        if (进入索引 != uint.max)
            throw new Exception("根计划：函数“" ~ 函数.函数键 ~
                "”根序言包含多个根帧进入调用。");
        进入索引 = cast(uint) i;
    }
    if (进入索引 == uint.max)
        return 协议;
    协议.存在 = true;
    const ref 进入条 = 函数.指令表[进入索引];
    if (进入条.参数槽位.length != 3)
        throw new Exception("根计划：函数“" ~ 函数.函数键 ~
            "”的根帧进入调用必须携带槽基址、值槽数与位图地址三个参数。");
    const 槽位号 位图地址槽 = 进入条.参数槽位[2];
    bool 找到位图首槽 = false;
    槽位号 首位图槽 = 无槽位;
    foreach (i; 0 .. 序言长)
    {
        const ref 条 = 函数.指令表[i];
        if (条.操作 == 操作码.取槽地址 && 条.结果槽位 == 位图地址槽)
        {
            首位图槽 = 条.源槽位;
            找到位图首槽 = true;
            break;
        }
    }
    if (!找到位图首槽 || 首位图槽 == 无槽位)
        throw new Exception("根计划：函数“" ~ 函数.函数键 ~
            "”根序言缺少位图地址的取槽地址指令。");
    uint 值槽数 = 0;
    foreach (槽; 函数.槽位表)
    {
        if (槽.类别 == 槽位类别.值)
            ++值槽数;
    }
    if (值槽数 == 0)
        throw new Exception("根计划：函数“" ~ 函数.函数键 ~
            "”登记了根帧但缺少值槽位。");
    const uint 位图字数 = (值槽数 + 63) / 64;
    foreach (j; 0 .. 位图字数)
    {
        const ulong 槽号 = cast(ulong) 首位图槽 + j;
        if (槽号 >= 函数.槽位表.length ||
            函数.槽位表[cast(size_t) 槽号].类别 != 槽位类别.字)
            throw new Exception("根计划：函数“" ~ 函数.函数键 ~
                "”的连续位图字槽位缺失或不是字槽。");
        协议.位图槽 ~= cast(uint) 槽号;
    }
    return 协议;
}

private ulong[] 计算安全点掩码(const ref 根活性结果 活性, size_t 指令索引,
    size_t 位图字数)
{
    auto 掩码 = new ulong[位图字数];
    foreach (序号; 0 .. 活性.值槽数)
    {
        if (序号 >= 活性.指令前活跃[指令索引].length ||
            !活性.指令前活跃[指令索引][序号])
            continue;
        const size_t 字 = 序号 / 64;
        if (字 >= 掩码.length)
            continue;
        const uint 位 = cast(uint)(序号 % 64);
        掩码[字] |= 1UL << 位;
    }
    return 掩码;
}

private bool 已存在掩码(const ref 中间函数 函数, size_t 指令索引,
    const uint[] 位图槽, const ulong[] 掩码)
{
    const size_t 字数 = 位图槽.length;
    if (字数 == 0)
        return true;
    if (指令索引 < 字数)
        return false;
    foreach (j; 0 .. 字数)
    {
        const ref 条 = 函数.指令表[指令索引 - 字数 + j];
        if (条.操作 != 操作码.立即数 || 条.结果槽位 != 位图槽[j] ||
            条.立即字 != 掩码[j])
            return false;
    }
    return true;
}

/// 在已链接、已优化模块上为全部值函数规划精确根活跃位图。
/// 对每个回收安全点之前插入每个位图字的立即数掩码写，掩码来自值槽级根活性；
/// 不修改根序言前缀长度，不改变值槽，不新增值槽。重复执行且掩码一致时不修改模块。
/// 仅处理根序言含根帧进入调用的值函数；未启用根帧协议的无关模块保持原样。
/// 返回是否修改了模块；模块未链接或根帧协议缺失位图信息时抛出异常。
bool 规划活跃根(ref 中间模块 模块)
{
    if (模块.状态 != 链接状态.已链接)
        throw new Exception("根计划：模块尚未链接。");
    bool 任意修改 = false;
    foreach (ref 函数; 模块.函数表)
    {
        if (函数.模式 != 函数模式.值 || 函数.指令表.length == 0)
            continue;
        const auto 协议 = 查找根帧协议(模块, 函数);
        if (!协议.存在)
            continue;
        const auto 控制流 = 构建控制流图(函数);
        const auto 活性 = 分析根活性(函数, 控制流);
        auto 旧表 = 函数.指令表;
        auto 旧到新 = new uint[旧表.length];
        指令[] 新表;
        bool 函数修改 = false;
        foreach (i, 条; 旧表)
        {
            if (是根回收安全点(模块, 函数, i))
            {
                const auto 掩码 = 计算安全点掩码(活性, i, 协议.位图槽.length);
                if (!已存在掩码(函数, i, 协议.位图槽, 掩码))
                {
                    foreach (j; 0 .. 协议.位图槽.length)
                    {
                        auto 条写 = 指令.立即数(协议.位图槽[j], 掩码[j]);
                        条写.行 = 条.行;
                        条写.列 = 条.列;
                        条写.文件 = 条.文件;
                        新表 ~= 条写;
                    }
                    函数修改 = true;
                }
            }
            旧到新[i] = cast(uint) 新表.length;
            新表 ~= 条;
        }
        if (!函数修改)
            continue;
        同步指令映射(函数, 旧到新, cast(uint) 新表.length, false);
        函数.指令表 = 新表;
        任意修改 = true;
    }
    return 任意修改;
}
