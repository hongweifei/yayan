module 降级.常量求值;

import std.conv : to;
import std.math : isFinite, isNaN, trunc, pow;

import 语言.语法树;
import 语言.内置 : 是内置常量, 查找简单内置, 简单内置;
import 语言.类型;
import 后端.中间表示.基础;
import 降级.环境;
import 降级.标量;

private 常量值 无效常量()
{
    常量值 值;
    值.有效 = false;
    return 值;
}

private bool 是整数标签(值标签 标签)
{
    switch (标签)
    {
        case 值标签.整数:
        case 值标签.字节:
        case 值标签.长整数:
        case 值标签.地址:
        case 值标签.八位有符号整数:
        case 值标签.十六位有符号整数:
        case 值标签.十六位无符号整数:
        case 值标签.三十二位无符号整数:
        case 值标签.六十四位无符号整数:
            return true;
        default:
            return false;
    }
}

private 常量值 整数常量(ulong 位, string 类型)
{
    类型 = 规范类型名(类型);
    常量值 值;
    值.有效 = true;
    值.类型 = 类型;
    if (类型 == 地址类型)
    {
        值.标签 = 值标签.地址;
        值.载荷 = 位;
    }
    else if (是定宽整数(类型))
    {
        值.标签 = 标量标签(类型);
        值.载荷 = 规范定宽位(位, 类型);
    }
    else
    {
        值.标签 = 值标签.整数;
        值.载荷 = 规范定宽位(位, 三十二位有符号整数类型);
        值.类型 = 三十二位有符号整数类型;
    }
    return 值;
}

private 常量值 数值常量(double 数)
{
    常量值 值;
    值.有效 = true;
    值.标签 = 值标签.数值;
    值.载荷 = 双精度位模式(数);
    值.类型 = 数值类型;
    return 值;
}

private 常量值 真伪常量(bool 值)
{
    常量值 结果;
    结果.有效 = true;
    结果.标签 = 值标签.真伪;
    结果.载荷 = 值 ? 1 : 0;
    结果.类型 = 真伪类型;
    return 结果;
}

private 常量值 文本常量(string 文)
{
    常量值 值;
    值.有效 = true;
    值.标签 = 值标签.文本;
    值.文本 = 文;
    值.类型 = 文本类型;
    return 值;
}

private 常量值 空常量()
{
    常量值 值;
    值.有效 = true;
    值.标签 = 值标签.空;
    值.类型 = 空类型;
    return 值;
}

private double 取浮点值(const ref 常量值 值)
{
    if (值.标签 == 值标签.数值)
        return 位模式双精度(值.载荷);
    if (值.标签 == 值标签.真伪)
        return 值.载荷 != 0 ? 1.0 : 0.0;
    if (是整数标签(值.标签))
    {
        if (是有符号标签(值.标签, 值.类型))
            return cast(double) cast(long) 值.载荷;
        return cast(double) 值.载荷;
    }
    return 0.0;
}

private bool 是有符号标签(值标签 标签, string 类型)
{
    if (类型.length > 0)
    {
        auto 规范 = 规范类型名(类型);
        if (规范 == 地址类型)
            return false;
        if (是定宽整数(规范))
            return 是有符号整数(规范);
    }
    return 标签 == 值标签.整数 || 标签 == 值标签.长整数 ||
        标签 == 值标签.八位有符号整数 || 标签 == 值标签.十六位有符号整数;
}

private bool 取真值(const ref 常量值 值)
{
    if (!值.有效)
        return false;
    switch (值.标签)
    {
        case 值标签.空: return false;
        case 值标签.真伪: return 值.载荷 != 0;
        case 值标签.数值: return 位模式双精度(值.载荷) != 0.0;
        case 值标签.文本: return 值.文本.length > 0;
        default: return 值.载荷 != 0;
    }
}

private string 节点类型(const ref 节点 节点值)
{
    if (节点值.类型.length > 0)
        return 规范类型名(节点值.类型);
    switch (节点值.类)
    {
        case 节点类.字面数: return 数值类型;
        case 节点类.字面文: return 文本类型;
        case 节点类.字面真伪: return 真伪类型;
        case 节点类.字面空: return 空类型;
        case 节点类.二元:
            if (节点值.名 == "大于" || 节点值.名 == "小于" ||
                节点值.名 == "大于等于" || 节点值.名 == "小于等于" ||
                节点值.名 == "等于" || 节点值.名 == "不等于" ||
                节点值.名 == "且" || 节点值.名 == "或" || 节点值.名 == "异或")
                return 真伪类型;
            if (节点值.名 == "幂")
                return 数值类型;
            if (节点值.子.length >= 2)
            {
                auto 左 = 节点类型(节点值.子[0]);
                auto 右 = 节点类型(节点值.子[1]);
                if (左 == 数值类型 || 右 == 数值类型)
                    return 数值类型;
                if (左 == 文本类型 || 右 == 文本类型)
                    return 文本类型;
                if (左 == 地址类型 || 右 == 地址类型)
                    return 节点值.名 == "减" && 左 == 地址类型 && 右 == 地址类型
                        ? 六十四位有符号整数类型 : 地址类型;
                if (是定宽整数(左) && 是定宽整数(右))
                {
                    auto 公共 = 公共整数类型(左, 右);
                    return 公共.length > 0 ? 公共 : 任意类型;
                }
            }
            return 任意类型;
        case 节点类.一元:
            if (节点值.名 == "非")
                return 真伪类型;
            if (节点值.子.length > 0)
            {
                auto 子型 = 节点类型(节点值.子[0]);
                if (节点值.名 == "取反")
                    return 是定宽整数(子型) ? 子型 : 任意类型;
                if (节点值.名 == "负")
                    return 是定宽整数(子型) ? 子型 : 数值类型;
            }
            return 任意类型;
        case 节点类.调用:
        {
            if (auto 元 = 查找简单内置(节点值.名))
                return 规范类型名(元.结果类型);
            if (节点值.名 == "地址")
                return 地址类型;
            return 任意类型;
        }
        default:
            return 任意类型;
    }
}

private bool 取整数值(const ref 常量值 值, out long 有符号值, out ulong 无符号值)
{
    有符号值 = 0;
    无符号值 = 0;
    if (!是整数标签(值.标签) && 值.标签 != 值标签.真伪)
        return false;
    if (值.标签 == 值标签.真伪)
    {
        有符号值 = 值.载荷 != 0 ? 1 : 0;
        无符号值 = cast(ulong) 有符号值;
        return true;
    }
    if (是有符号标签(值.标签, 值.类型))
    {
        有符号值 = cast(long) 值.载荷;
        无符号值 = 值.载荷;
    }
    else
    {
        无符号值 = 值.载荷;
        有符号值 = cast(long) 值.载荷;
    }
    return true;
}

private ulong 目标掩码(string 类型)
{
    类型 = 规范类型名(类型);
    if (类型 == 地址类型 || 类型 == 六十四位有符号整数类型 ||
        类型 == 六十四位无符号整数类型)
        return ulong.max;
    auto 位宽 = 整数位宽(类型);
    return 位宽 >= 64 ? ulong.max : (1UL << 位宽) - 1;
}

private bool 有效值转换(const ref 常量值 源, string 目标, out ulong 位)
{
    位 = 0;
    目标 = 规范类型名(目标);
    bool 目标无符号 = 目标 == 地址类型 || 是无符号整数(目标);
    uint 宽 = 目标 == 地址类型 ? 64 : 整数位宽(目标);
    if (宽 == 0)
        return false;
    ulong 掩 = 宽 >= 64 ? ulong.max : (1UL << 宽) - 1;
    if (源.标签 == 值标签.数值)
    {
        double 数 = 位模式双精度(源.载荷);
        if (!isFinite(数))
            return false;
        数 = trunc(数);
        if (目标无符号)
        {
            double 上 = 宽 == 64 ? 18446744073709551616.0 : cast(double)(掩 + 1);
            if (数 < 0.0 || 数 >= 上)
                return false;
            auto 无 = cast(ulong) 数;
            if (宽 < 64 && 无 > 掩)
                return false;
            位 = 无;
            return true;
        }
        double 正界 = 宽 == 64 ? 9223372036854775808.0 : cast(double)(1UL << (宽 - 1));
        if (数 < -正界 || 数 >= 正界)
            return false;
        long 有 = cast(long) 数;
        位 = cast(ulong) 有;
        return true;
    }
    long 有源;
    ulong 无源;
    if (!取整数值(源, 有源, 无源))
        return false;
    bool 源有符号 = 是有符号标签(源.标签, 源.类型);
    if (目标无符号)
    {
        if (源有符号 && 有源 < 0)
            return false;
        ulong 值 = 源有符号 ? cast(ulong) 有源 : 无源;
        if (宽 < 64 && 值 > 掩)
            return false;
        位 = 值 & 掩;
        return true;
    }
    if (源有符号)
    {
        long 下 = 宽 == 64 ? long.min : -(1L << (宽 - 1));
        long 上 = 宽 == 64 ? long.max : (1L << (宽 - 1)) - 1;
        if (有源 < 下 || 有源 > 上)
            return false;
        位 = 规范定宽位(cast(ulong) 有源, 目标);
        return true;
    }
    ulong 上 = 宽 == 64 ? cast(ulong) long.max : (1UL << (宽 - 1)) - 1;
    if (无源 > 上)
        return false;
    位 = 规范定宽位(无源, 目标);
    return true;
}

private 常量值 位模式转换(const ref 常量值 源, string 目标)
{
    if (!源.有效)
        return 无效常量();
    目标 = 规范类型名(目标);
    if (源.标签 == 值标签.文本 || 源.标签 == 值标签.表 ||
        源.标签 == 值标签.空 || 源.标签 == 值标签.真伪)
        return 无效常量();
    if (目标 == 地址类型)
    {
        常量值 值;
        值.有效 = true;
        值.标签 = 值标签.地址;
        值.载荷 = 源.载荷;
        值.类型 = 目标;
        return 值;
    }
    if (!是定宽整数(目标))
        return 无效常量();
    return 整数常量(源.载荷, 目标);
}

private 常量值 求值文本转换(const ref 常量值 源)
{
    if (!源.有效)
        return 无效常量();
    if (源.标签 == 值标签.文本)
        return 源;
    if (源.标签 == 值标签.空)
        return 文本常量("空");
    if (源.标签 == 值标签.真伪)
        return 文本常量(源.载荷 != 0 ? "真" : "假");
    long 有;
    ulong 无;
    if (!取整数值(源, 有, 无))
        return 无效常量();
    if (是有符号标签(源.标签, 源.类型))
        return 文本常量(to!string(有));
    return 文本常量(to!string(无));
}

private 常量值 求值数值转换(const ref 常量值 源)
{
    if (!源.有效)
        return 无效常量();
    if (源.标签 == 值标签.数值)
        return 源;
    if (源.标签 == 值标签.文本)
    {
        try
            return 数值常量(to!double(源.文本));
        catch (Exception)
            return 无效常量();
    }
    long 有;
    ulong 无;
    if (!取整数值(源, 有, 无))
        return 无效常量();
    if (是有符号标签(源.标签, 源.类型))
        return 数值常量(cast(double) 有);
    return 数值常量(cast(double) 无);
}

class 常量求值器
{
    降级环境 环境;

    this(降级环境 环境)
    {
        this.环境 = 环境;
    }

    常量值 求值(ref const 节点 节点值)
    {
        switch (节点值.类)
        {
            case 节点类.字面数:
            {
                auto 类型 = 节点值.类型.length > 0
                    ? 规范类型名(节点值.类型) : 数值类型;
                if (类型 == 数值类型)
                    return 数值常量(节点值.数);
                if (类型 == 真伪类型)
                    return 真伪常量(节点值.数 != 0 || 节点值.有整数值);
                if (类型 == 地址类型)
                {
                    常量值 值;
                    值.有效 = true;
                    值.标签 = 值标签.地址;
                    值.载荷 = 原始字面量位按类型(节点值, 类型);
                    值.类型 = 类型;
                    return 值;
                }
                if (是定宽整数(类型))
                    return 整数常量(原始字面量位按类型(节点值, 类型), 类型);
                if (类型 == 裸指针类型)
                {
                    常量值 值;
                    值.有效 = true;
                    值.标签 = 值标签.裸指针;
                    值.载荷 = 0;
                    值.类型 = 类型;
                    return 值;
                }
                return 无效常量();
            }
            case 节点类.字面文:
                return 文本常量(节点值.文);
            case 节点类.字面真伪:
                return 真伪常量(节点值.布尔);
            case 节点类.字面空:
                return 空常量();
            case 节点类.名称:
            {
                if (是内置常量(节点值.名))
                {
                    if (节点值.名 == "空指针")
                    {
                        常量值 值;
                        值.有效 = true;
                        值.标签 = 值标签.裸指针;
                        值.载荷 = 0;
                        值.类型 = 裸指针类型;
                        return 值;
                    }
                    return 数值常量(内置常量数值(节点值.名));
                }
                return 求常量节点(节点值.符号, 节点值.完整键, 节点值.名);
            }
            case 节点类.一元:
                return 求一元(节点值);
            case 节点类.二元:
                return 求二元(节点值);
            case 节点类.调用:
                return 求转换调用(节点值);
            case 节点类.类型判断:
                if (节点值.结论 == "真" || 节点值.结论 == "假")
                    return 真伪常量(节点值.结论 == "真");
                return 无效常量();
            case 节点类.细化校验:
                if (节点值.子.length > 0)
                    return 求值(节点值.子[0]);
                return 无效常量();
            default:
                return 无效常量();
        }
    }

    常量值 求值节点(int 符号)
    {
        return 求常量节点(符号, "", "");
    }

    常量值 求常量节点(int 符号, string 完整键, string 名称)
    {
        if (符号 > 0)
        {
            常量值 缓存;
            if (环境.取常量缓存(符号, 缓存))
                return 缓存;
        }
        auto 位置 = 环境.查常量节点(符号, 完整键, 名称);
        if (位置 is null)
            return 无效常量();
        if (位置.符号 > 0 && 位置.符号 in 环境.常量求值中)
            return 无效常量();
        if (位置.符号 > 0)
            环境.常量求值中[位置.符号] = true;
        常量值 值 = 位置.子.length > 0 ? 求值(位置.子[0]) : 空常量();
        if (位置.符号 > 0)
        {
            环境.常量求值中.remove(位置.符号);
            环境.设常量缓存(位置.符号, 值);
        }
        return 值;
    }

    private 常量值 求一元(ref const 节点 节点值)
    {
        if (节点值.子.length == 0)
            return 无效常量();
        auto 子 = 求值(节点值.子[0]);
        if (!子.有效)
            return 无效常量();
        if (节点值.名 == "非")
            return 真伪常量(!取真值(子));
        if (节点值.名 == "取反")
        {
            auto 目标 = 节点类型(节点值);
            if (!是定宽整数(目标))
                return 无效常量();
            return 整数常量(~子.载荷, 目标);
        }
        if (节点值.名 == "负")
        {
            auto 目标 = 节点类型(节点值);
            if (目标 == 数值类型 || 子.标签 == 值标签.数值)
            {
                double 数 = -取浮点值(子);
                return 数值常量(数);
            }
            if (是定宽整数(目标))
                return 整数常量(0UL - 子.载荷, 目标);
            if (目标 == 地址类型)
                return 无效常量();
            if (是整数标签(子.标签))
                return 整数常量(0UL - 子.载荷, 目标);
        }
        return 无效常量();
    }

    private 常量值 求二元(ref const 节点 节点值)
    {
        if (节点值.子.length < 2)
            return 无效常量();
        auto 名 = 节点值.名;
        if (名 == "且" || 名 == "或")
        {
            auto 左 = 求值(节点值.子[0]);
            if (!左.有效)
                return 无效常量();
            if (名 == "且" && !取真值(左))
                return 真伪常量(false);
            if (名 == "或" && 取真值(左))
                return 真伪常量(true);
            auto 右 = 求值(节点值.子[1]);
            if (!右.有效)
                return 无效常量();
            return 真伪常量(取真值(右));
        }
        auto 左 = 求值(节点值.子[0]);
        auto 右 = 求值(节点值.子[1]);
        if (!左.有效 || !右.有效)
            return 无效常量();
        if (名 == "异或")
            return 真伪常量(取真值(左) != 取真值(右));

        auto 结果类型 = 节点类型(节点值);
        if (名 == "等于" || 名 == "不等于" || 名 == "大于" || 名 == "小于" ||
            名 == "大于等于" || 名 == "小于等于")
        {
            int 比较;
            if (!比较常量(左, 右, 比较))
                return 无效常量();
            int 期望 = 名 == "等于" || 名 == "不等于" ? 0 :
                名 == "大于" || 名 == "大于等于" ? 1 : -1;
            bool 是等 = 期望 == 0;
            bool 成立 = 是等 ? (比较 == 0) : (期望 > 0 ? 比较 > 0 : 比较 < 0);
            if (名 == "不等于")
                成立 = 比较 != 0;
            else if (名 == "小于等于")
                成立 = 比较 <= 0;
            else if (名 == "大于等于")
                成立 = 比较 >= 0;
            else if (名 == "小于")
                成立 = 比较 < 0;
            else if (名 == "大于")
                成立 = 比较 > 0;
            else if (名 == "等于")
                成立 = 比较 == 0;
            return 真伪常量(成立);
        }

        if (名 == "加" || 名 == "加入" || 名 == "追加")
        {
            if (左.标签 == 值标签.文本 && 右.标签 == 值标签.文本)
                return 文本常量(左.文本 ~ 右.文本);
        }

        if (结果类型 == 数值类型 || 名 == "幂")
        {
            double 甲 = 取浮点值(左);
            double 乙 = 取浮点值(右);
            double 果;
            switch (名)
            {
                case "加":
                case "加入":
                case "追加": 果 = 甲 + 乙; break;
                case "减": 果 = 甲 - 乙; break;
                case "乘": 果 = 甲 * 乙; break;
                case "除以":
                    if (乙 == 0.0)
                        return 无效常量();
                    果 = 甲 / 乙;
                    break;
                case "除":
                    if (甲 == 0.0)
                        return 无效常量();
                    果 = 乙 / 甲;
                    break;
                case "余":
                    if (乙 == 0.0)
                        return 无效常量();
                    果 = 甲 % 乙;
                    break;
                case "幂": 果 = pow(甲, 乙); break;
                default: return 无效常量();
            }
            return 数值常量(果);
        }

        if (结果类型 == 地址类型 || 结果类型 == 六十四位有符号整数类型 ||
            是定宽整数(结果类型) || 结果类型 == 任意类型)
        {
            string 目标 = 结果类型;
            if (目标 == 任意类型)
            {
                if (左.标签 == 值标签.地址 && 右.标签 == 值标签.地址 && 名 == "减")
                    目标 = 六十四位有符号整数类型;
                else if (是定宽整数(左.类型))
                    目标 = 左.类型;
                else if (是定宽整数(右.类型))
                    目标 = 右.类型;
                else
                    目标 = 三十二位有符号整数类型;
            }
            if (目标 == 地址类型 && (名 == "乘" || 名 == "除以" || 名 == "除" ||
                名 == "余" || 名 == "按位与" || 名 == "按位或" ||
                名 == "按位异或" || 名 == "左移" || 名 == "右移" || 名 == "幂"))
                return 无效常量();
            bool 无符号目标 = 目标 == 地址类型 || 是无符号整数(目标);
            ulong 甲位 = 左.载荷;
            ulong 乙位 = 右.载荷;
            ulong 掩 = 目标掩码(目标);
            switch (名)
            {
                case "加": case "加入": case "追加":
                    return 整数常量((甲位 + 乙位) & 掩, 目标);
                case "减":
                    return 整数常量((甲位 - 乙位) & 掩, 目标);
                case "乘":
                    return 整数常量((甲位 * 乙位) & 掩, 目标);
                case "按位与":
                    return 整数常量((甲位 & 乙位) & 掩, 目标);
                case "按位或":
                    return 整数常量((甲位 | 乙位) & 掩, 目标);
                case "按位异或":
                    return 整数常量((甲位 ^ 乙位) & 掩, 目标);
                case "除以":
                case "除":
                case "余":
                {
                    ulong 被 = 名 == "除" ? 乙位 : 甲位;
                    ulong 除 = 名 == "除" ? 甲位 : 乙位;
                    if (除 == 0)
                        return 无效常量();
                    if (无符号目标)
                    {
                        ulong 果 = 名 == "余" ? 被 % 除 : 被 / 除;
                        return 整数常量(果 & 掩, 目标);
                    }
                    long 被有 = cast(long) 规范定宽位(被, 目标);
                    long 除有 = cast(long) 规范定宽位(除, 目标);
                    if (被有 == long.min && 除有 == -1)
                        return 无效常量();
                    long 果 = 名 == "余" ? 被有 % 除有 : 被有 / 除有;
                    return 整数常量(cast(ulong) 果, 目标);
                }
                case "左移":
                case "右移":
                {
                    long 位 = cast(long) 规范定宽位(乙位, 三十二位有符号整数类型);
                    uint 宽 = 目标 == 地址类型 ? 64 : 整数位宽(目标);
                    if (位 < 0 || 位 >= 宽)
                        return 无效常量();
                    if (名 == "左移")
                        return 整数常量((甲位 << cast(uint) 位) & 掩, 目标);
                    if (无符号目标)
                        return 整数常量((甲位 >> cast(uint) 位) & 掩, 目标);
                    long 甲有 = cast(long) 规范定宽位(甲位, 目标);
                    return 整数常量(cast(ulong)(甲有 >> cast(uint) 位), 目标);
                }
                default:
                    return 无效常量();
            }
        }
        return 无效常量();
    }

    private bool 比较常量(const ref 常量值 左, const ref 常量值 右, out int 果)
    {
        果 = 0;
        if (左.标签 == 值标签.数值 || 右.标签 == 值标签.数值)
        {
            double 甲 = 取浮点值(左);
            double 乙 = 取浮点值(右);
            if (isNaN(甲) || isNaN(乙))
                return false;
            果 = 甲 < 乙 ? -1 : (甲 > 乙 ? 1 : 0);
            return true;
        }
        if (左.标签 == 值标签.文本 || 右.标签 == 值标签.文本)
        {
            if (左.标签 != 值标签.文本 || 右.标签 != 值标签.文本)
                return false;
            果 = 左.文本 < 右.文本 ? -1 : (左.文本 > 右.文本 ? 1 : 0);
            return true;
        }
        if (左.标签 == 值标签.空 || 右.标签 == 值标签.空)
        {
            if (左.标签 == 右.标签)
                果 = 0;
            else
                果 = 左.标签 == 值标签.空 ? -1 : 1;
            return true;
        }
        if (左.标签 == 值标签.真伪 || 右.标签 == 值标签.真伪)
        {
            long 甲;
            ulong 乙;
            long 丙;
            ulong 丁;
            if (!取整数值(左, 甲, 乙) || !取整数值(右, 丙, 丁))
                return false;
            auto 左值 = 左.标签 == 值标签.真伪 ? 甲 : 取浮点值(左);
            auto 右值 = 右.标签 == 值标签.真伪 ? 丙 : 取浮点值(右);
            果 = 左值 < 右值 ? -1 : (左值 > 右值 ? 1 : 0);
            return true;
        }
        if (!是整数标签(左.标签) || !是整数标签(右.标签))
            return false;
        bool 无符号 = !是有符号标签(左.标签, 左.类型) ||
            !是有符号标签(右.标签, 右.类型) ||
            左.标签 == 值标签.地址 || 右.标签 == 值标签.地址;
        if (无符号)
            果 = 左.载荷 < 右.载荷 ? -1 : (左.载荷 > 右.载荷 ? 1 : 0);
        else
        {
            long 甲 = cast(long) 左.载荷;
            long 乙 = cast(long) 右.载荷;
            果 = 甲 < 乙 ? -1 : (甲 > 乙 ? 1 : 0);
        }
        return true;
    }

    private 常量值 求转换调用(ref const 节点 节点值)
    {
        if (节点值.函数键.length > 0 || 节点值.子.length != 1)
            return 无效常量();
        auto 名 = 规范类型名(节点值.名);
        auto 参数 = 求值(节点值.子[0]);
        if (!参数.有效)
            return 无效常量();
        if (名 == "文本")
            return 求值文本转换(参数);
        if (名 == "数值")
            return 求值数值转换(参数);
        if (名 == "地址")
        {
            ulong 位;
            if (!有效值转换(参数, 地址类型, 位))
                return 无效常量();
            常量值 值;
            值.有效 = true;
            值.标签 = 值标签.地址;
            值.载荷 = 位;
            值.类型 = 地址类型;
            return 值;
        }
        if (是定宽整数(名))
        {
            ulong 位;
            if (!有效值转换(参数, 名, 位))
                return 无效常量();
            return 整数常量(位, 名);
        }
        auto 短名 = 节点值.名;
        string 位模式目标;
        if (短名.length > "位模式".length && 短名[0 .. "位模式".length] == "位模式")
            位模式目标 = 规范类型名(短名["位模式".length .. $]);
        else if (短名.length > "位模式".length &&
            短名[$ - "位模式".length .. $] == "位模式")
            位模式目标 = 规范类型名(短名[0 .. $ - "位模式".length]);
        if (位模式目标.length > 0 &&
            (位模式目标 == 地址类型 || 是定宽整数(位模式目标)))
            return 位模式转换(参数, 位模式目标);
        return 无效常量();
    }
}

/// 对常量声明或常量引用求值；失败时返回有效为假的结果，由降级器回退到运行期全局。
常量值 求值常量(降级环境 环境, ref const 节点 节点值)
{
    auto 器 = new 常量求值器(环境);
    return 器.求值(节点值);
}

常量值 求常量引用(降级环境 环境, ref const 节点 名称节点)
{
    auto 器 = new 常量求值器(环境);
    return 器.求常量节点(名称节点.符号, 名称节点.完整键, 名称节点.名);
}
