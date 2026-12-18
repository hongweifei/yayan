module 后端.中间表示.优化.运算性质;

import 后端.中间表示.基础 : 槽位号, 无槽位, 槽位类别;
import 后端.中间表示.指令 : 操作码, 指令, 取操作码模式;
import 后端.中间表示.模块 : 中间函数;

/// 允许参与全局值编号、可用表达式消除与循环不变量外提的纯字/浮点运算。
/// 排除字除法与取余、浮点除法/取余/幂、浮点转整数等可能陷阱或依赖异常环境的运算，
/// 以及内存、端口、系统调用、装箱值、取地址和地址对象指令。
bool 是允许纯运算(操作码 操作)
{
    switch (操作)
    {
        case 操作码.字加:
        case 操作码.字减:
        case 操作码.字乘:
        case 操作码.字按位与:
        case 操作码.字按位或:
        case 操作码.字按位异或:
        case 操作码.字取反:
        case 操作码.字左移:
        case 操作码.字右移:
        case 操作码.字比较:
        case 操作码.符号扩展:
        case 操作码.零扩展:
        case 操作码.截断:
        case 操作码.整数转浮点:
        case 操作码.浮点加:
        case 操作码.浮点减:
        case 操作码.浮点乘:
        case 操作码.浮点负:
        case 操作码.浮点比较:
            return true;
        default:
            return false;
    }
}

/// 判断槽位是否为有效且未被取地址的字槽。
bool 是有效字槽(const ref 中间函数 函数, uint 槽, const ref bool[] 取地址槽)
{
    if (槽 == 无槽位 || 槽 >= 函数.槽位表.length)
        return false;
    if (函数.槽位表[槽].类别 != 槽位类别.字)
        return false;
    if (槽 < 取地址槽.length && 取地址槽[槽])
        return false;
    return true;
}

/// 判断指令是否为可参与可用表达式与循环外提的纯字/浮点运算候选：
/// 允许的操作码、字槽结果、全部读取槽为未被取地址的合法字槽，且不读参数槽。
bool 是纯运算候选(const ref 中间函数 函数, const ref 指令 条,
    const ref bool[] 取地址槽)
{
    if (!是允许纯运算(条.操作))
        return false;
    const auto 模式 = 取操作码模式(条.操作);
    if (!模式.写结果槽位 || !模式.读源槽内容)
        return false;
    if (模式.读参数槽内容)
        return false;
    if (!是有效字槽(函数, 条.结果槽位, 取地址槽))
        return false;
    if (!是有效字槽(函数, 条.源槽位, 取地址槽))
        return false;
    if (模式.读次槽内容 && !是有效字槽(函数, 条.次槽位, 取地址槽))
        return false;
    return true;
}

/// 提取指令按操作码模式读取的字槽操作数；未读取的字段返回无槽位。
void 取纯运算操作数(const ref 指令 条, out 槽位号 源槽位, out 槽位号 次槽位)
{
    const auto 模式 = 取操作码模式(条.操作);
    源槽位 = 模式.读源槽内容 ? 条.源槽位 : 无槽位;
    次槽位 = 模式.读次槽内容 ? 条.次槽位 : 无槽位;
}

/// 指令读取的字槽操作数是否包含指定槽位。
bool 指令读取槽(const ref 指令 条, uint 槽)
{
    if (槽 == 无槽位)
        return false;
    const auto 模式 = 取操作码模式(条.操作);
    if (模式.读源槽内容 && 条.源槽位 == 槽)
        return true;
    if (模式.读次槽内容 && 条.次槽位 == 槽)
        return true;
    if (模式.读参数槽内容)
    {
        foreach (项; 条.参数槽位)
        {
            if (项 == 槽)
                return true;
        }
    }
    return false;
}
