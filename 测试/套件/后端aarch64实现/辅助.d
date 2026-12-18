module 测试.套件.后端aarch64实现.辅助;

import 后端.中间表示.基础 : 槽位类别, 值标签, 组装低字;
import 后端.中间表示.指令 : 指令;
import 后端.中间表示.模块 : 中间模块, 中间函数, 槽位信息, 函数模式, 文本常量,
    入口函数键, 查找函数索引;
import 后端.中间表示.链接 : 链接模块;
import 后端.中间表示.链接契约 : 链接契约;
import 后端.接口.映像材料 : 映像材料;
import 后端.格式.公共.字节缓冲 : 取u32;

uint 加字槽(ref 中间函数 函, string 名称)
{
    槽位信息 信息;
    信息.编号 = cast(uint)函.槽位表.length;
    信息.类别 = 槽位类别.字;
    信息.名称 = 名称;
    函.槽位表 ~= 信息;
    return 信息.编号;
}

uint 加值槽(ref 中间函数 函, string 名称, bool 是返回 = false)
{
    槽位信息 信息;
    信息.编号 = cast(uint)函.槽位表.length;
    信息.类别 = 槽位类别.值;
    信息.名称 = 名称;
    信息.是返回 = 是返回;
    函.槽位表 ~= 信息;
    return 信息.编号;
}

中间函数 造原始函数(string 键, string 显示名)
{
    中间函数 函;
    函.函数键 = 键;
    函.显示名 = 显示名;
    函.模式 = 函数模式.原始;
    return 函;
}

中间模块 造最小模块()
{
    中间模块 模;
    模.入口函数键 = 入口函数键;
    模.文本常量表 ~= 文本常量(cast(ubyte[])"你好".dup);
    中间函数 函;
    函.函数键 = 入口函数键;
    函.显示名 = "顶层程序";
    函.模式 = 函数模式.值;
    const 返回槽 = 加值槽(函, "返回值", true);
    函.返回槽位 = 返回槽;
    函.指令表 ~= 指令.值置空(返回槽);
    函.指令表 ~= 指令.返回(返回槽);
    模.函数表 ~= 函;
    链接测试模块(模);
    return 模;
}

ulong 读小端64(const(ubyte)[] 字节, ulong 偏移)
{
    ulong 值 = 0;
    foreach (序号; 0 .. 8)
        值 |= cast(ulong)字节[cast(size_t)偏移 + 序号] << (8 * 序号);
    return 值;
}

uint 材料函数偏移(const ref 映像材料 材料, string 名称)
{
    foreach (项; 材料.函数表)
        if (项.名称 == 名称)
            return cast(uint)项.偏移;
    return uint.max;
}

uint 代码字(const ref 映像材料 材料, ulong 偏移)
{
    return 取u32(材料.代码, 偏移, "AArch64 测试代码");
}

int 统计代码字(const ref 映像材料 材料, ulong 起点, ulong 终点, uint 字)
{
    int 次数 = 0;
    for (ulong 位置 = 起点; 位置 + 4 <= 终点; 位置 += 4)
        if (代码字(材料, 位置) == 字)
            次数++;
    return 次数;
}

bool 代码包含序列(const ref 映像材料 材料, ulong 起点, ulong 终点, const(uint)[] 序列)
{
    if (序列.length == 0)
        return true;
    const ulong 字节数 = cast(ulong)序列.length * 4;
    for (ulong 位置 = 起点; 位置 + 字节数 <= 终点; 位置 += 4)
    {
        bool 相符 = true;
        foreach (序号, 字; 序列)
        {
            if (代码字(材料, 位置 + cast(ulong)序号 * 4) != 字)
            {
                相符 = false;
                break;
            }
        }
        if (相符)
            return true;
    }
    return false;
}

ulong 找函数终点(const ref 映像材料 材料, ulong 起点)
{
    ulong 终点 = 材料.代码.length;
    foreach (项; 材料.函数表)
        if (项.偏移 > 起点 && 项.偏移 < 终点)
            终点 = 项.偏移;
    return 终点;
}

long 解析无条件分支位移(uint 字)
{
    int 立即 = cast(int)(字 & 0x03FFFFFFu);
    if ((立即 & 0x02000000) != 0)
        立即 |= ~0x03FFFFFF;
    return cast(long)立即 * 4;
}

ulong 找反向无条件分支(const ref 映像材料 材料, ulong 起点, ulong 终点, out ulong 目标)
{
    目标 = 0;
    for (ulong 位置 = 起点; 位置 + 4 <= 终点; 位置 += 4)
    {
        const uint 字 = 代码字(材料, 位置);
        if ((字 & 0xFC000000u) != 0x14000000u)
            continue;
        const long 差值 = 解析无条件分支位移(字);
        const long 绝对 = cast(long)位置 + 差值;
        if (绝对 < cast(long)位置)
        {
            目标 = cast(ulong)绝对;
            return 位置;
        }
    }
    return ulong.max;
}

ulong 找函数区间调用(const ref 映像材料 材料, ulong 起点, ulong 终点, ulong 目标)
{
    for (ulong 位置 = 起点; 位置 + 4 <= 终点; 位置 += 4)
    {
        const uint 字 = 代码字(材料, 位置);
        if ((字 & 0xFC000000u) != 0x94000000u)
            continue;
        int 立即 = cast(int)(字 & 0x03FFFFFFu);
        if ((立即 & 0x02000000) != 0)
            立即 |= ~0x03FFFFFF;
        const long 调用目标 = cast(long)位置 + cast(long)立即 * 4;
        if (调用目标 == cast(long)目标)
            return 位置;
    }
    return ulong.max;
}

bool 函数区间调用(const ref 映像材料 材料, ulong 起点, ulong 终点, ulong 目标)
{
    return 找函数区间调用(材料, 起点, 终点, 目标) != ulong.max;
}

/// 为直接构造的后端测试模块补齐链接契约并执行链接，解析入口、调用目标与可选运行库钩子。
void 链接测试模块(ref 中间模块 模)
{
    链接契约 契约;
    void 填(ref string 角色, string 键)
    {
        if (查找函数索引(模, 键) >= 0)
            角色 = 键;
    }
    填(契约.初始化, "运行库·初始化");
    填(契约.设置参数, "运行库·设置参数");
    填(契约.关闭, "运行库·关闭");
    填(契约.进入函数, "运行库·进入函数");
    填(契约.离开函数, "运行库·离开函数");
    填(契约.设置位置, "运行库·设置位置");
    填(契约.根帧进入, "运行库·根帧进入");
    填(契约.根帧离开, "运行库·根帧离开");
    填(契约.注册全局, "运行库·注册全局");
    链接模块(模, 契约);
}
