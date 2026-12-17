module 降级.原始函数.定义与推断;

import 语言.语法树;
import 语言.内置 : 是内置常量;
import 语言.类型;
import 后端.中间表示.基础;
import 后端.中间表示.指令;
import 后端.中间表示.模块;
import 降级.环境;
import 降级.标量;

mixin template 原始函数定义与推断()
{
    void 定义函数(ref const 节点 函数定义)
    {
        auto 键 = 函数定义.函数键.length > 0 ? 函数定义.函数键 : 函数定义.名;
        auto 签名位置 = 键 in 环境.函数签名表;
        if (签名位置 !is null)
        {
            auto 签名 = *签名位置;
            返回类型 = 签名.返回类型;
            参数类型 = 签名.参数类型;
        }
        else
        {
            参数类型 = 函数定义.类型表.dup;
            返回类型 = 函数定义.类型.length > 0 ? 函数定义.类型 : 空类型;
        }
        if (返回类型.length == 0)
            返回类型 = 空类型;
        foreach (i, 名称; 函数定义.名表)
        {
            auto 类型 = i < 参数类型.length && 参数类型[i].length > 0
                ? 参数类型[i] : 任意类型;
            auto 槽位 = 构建.分配字槽位(名称, 类型, true, false);
            参数槽位 ~= 槽位;
            auto 符号 = i < 函数定义.参数符号.length ? 函数定义.参数符号[i] : 0;
            构建.绑定符号(符号, 名称, 槽位);
            登记变量类型(符号, 名称, 类型);
        }
        if (返回类型 != 空类型)
            返回槽位 = 构建.分配字槽位("返回值", 返回类型, false, true);
        构建.函数.参数槽位 = 参数槽位;
        构建.函数.参数类型 = 参数类型;
        构建.函数.返回槽位 = 返回槽位;
        构建.函数.返回类型 = 返回类型;
        if (函数定义.子.length > 0)
            降级语句(函数定义.子[0]);
        收尾返回();
    }

    void 定义顶层(ref const 节点 程序)
    {
        返回类型 = 空类型;
        foreach (子; 程序.子)
        {
            auto 类 = 子.类;
            if (类 == 节点类.函数定义 || 类 == 节点类.记录定义 ||
                类 == 节点类.映射定义 || 类 == 节点类.枚举定义 ||
                类 == 节点类.细化定义 || 类 == 节点类.注释)
                continue;
            构建.开始语句(子);
            if (类 == 节点类.声明)
                降级声明(子, true);
            else
                降级语句(子);
        }
        收尾返回();
    }

    private void 收尾返回()
    {
        if (返回槽位 != 无槽位)
        {
            auto 零槽 = 构建.立即字槽(0);
            构建.发出(指令.复制字(返回槽位, 零槽));
            构建.发出(指令.返回(返回槽位));
        }
        else
            构建.发出(指令.返回(无槽位));
    }

    private void 登记变量类型(int 符号, string 名称, string 类型)
    {
        auto 实际 = 类型.length > 0 ? 类型 : 任意类型;
        if (符号 > 0)
            符号类型表[符号] = 实际;
        if (名称.length > 0)
            名称类型表[名称] = 实际;
    }

    private string 查类型(int 符号, string 名称)
    {
        if (符号 > 0)
        {
            auto 位置 = 符号 in 符号类型表;
            if (位置 !is null)
                return *位置;
        }
        if (名称.length > 0)
        {
            auto 位置 = 名称 in 名称类型表;
            if (位置 !is null)
                return *位置;
        }
        auto 全局 = 环境.查找全局(符号, 名称);
        if (全局 >= 0)
            return 环境.模块.全局变量表[全局].类型;
        return 任意类型;
    }

    private string 表达式类型(ref const 节点 节点值)
    {
        if (节点值.类型.length > 0)
            return 节点值.类型;
        switch (节点值.类)
        {
            case 节点类.字面数:
                return 数值类型;
            case 节点类.字面文:
                return 文本类型;
            case 节点类.字面真伪:
            case 节点类.类型判断:
                return 真伪类型;
            case 节点类.字面空:
                return 空类型;
            case 节点类.名称:
                if (是内置常量(节点值.名))
                    return 数值类型;
                return 查类型(节点值.符号, 节点值.名);
            case 节点类.一元:
                if (节点值.名 == "负")
                {
                    auto 子类型 = 节点值.子.length > 0 ? 表达式类型(节点值.子[0]) : 任意类型;
                    if (子类型 == 长整数类型)
                        return 长整数类型;
                    if (是整数标量类型(子类型))
                        return 整数类型;
                    return 数值类型;
                }
                if (节点值.名 == "取反")
                {
                    auto 子类型 = 节点值.子.length > 0 ? 表达式类型(节点值.子[0]) : 任意类型;
                    if (子类型 == 长整数类型)
                        return 长整数类型;
                    if (子类型 == 地址类型)
                        return 地址类型;
                    return 整数类型;
                }
                return 真伪类型;
            case 节点类.二元:
            {
                auto 名 = 节点值.名;
                if (名 == "大于" || 名 == "小于" || 名 == "大于等于" ||
                    名 == "小于等于" || 名 == "等于" || 名 == "不等于" ||
                    名 == "且" || 名 == "或" || 名 == "异或")
                    return 真伪类型;
                if (名 == "幂")
                    return 数值类型;
                if (节点值.子.length < 2)
                    return 任意类型;
                auto 左 = 表达式类型(节点值.子[0]);
                auto 右 = 表达式类型(节点值.子[1]);
                if (左 == 数值类型 || 右 == 数值类型)
                    return 数值类型;
                if (左 == 文本类型 || 右 == 文本类型)
                    return 文本类型;
                if (左 == 地址类型 || 右 == 地址类型)
                {
                    if (名 == "减" && 左 == 地址类型 && 右 == 地址类型)
                        return 长整数类型;
                    return 地址类型;
                }
                if (左 == 长整数类型 || 右 == 长整数类型)
                    return 长整数类型;
                if (是整数标量类型(左) || 是整数标量类型(右))
                    return 整数类型;
                return 任意类型;
            }
            case 节点类.调用:
            {
                if (节点值.函数键.length > 0)
                {
                    auto 位置 = 节点值.函数键 in 环境.函数签名表;
                    if (位置 !is null)
                        return (*位置).返回类型;
                    return 任意类型;
                }
                return 内置返回类型(节点值.名);
            }
            case 节点类.枚举字面:
                return 节点值.类型.length > 0 ? 节点值.类型 : 任意类型;
            case 节点类.细化校验:
                return 节点值.类型.length > 0 ? 节点值.类型 : 任意类型;
            case 节点类.表字面:
                if (节点值.名 == 映射类型)
                    return 节点值.类型.length > 0 ? 节点值.类型 : 映射类型;
                if (节点值.类型.length > 0)
                    return 节点值.类型;
                return 表类型;
            default:
                return 任意类型;
        }
    }

    private string 内置返回类型(string 名)
    {
        switch (名)
        {
            case "长度": return 数值类型;
            case "文本": return 文本类型;
            case "数值": return 数值类型;
            case "整数": return 整数类型;
            case "长整数": return 长整数类型;
            case "地址": return 地址类型;
            case "字节": return 字节类型;
            case "类型": return 文本类型;
            case "项": return 任意类型;
            case "取字段": return 任意类型;
            case "取映射": return 任意类型;
            case "映射含键": return 真伪类型;
            case "映射长度": return 数值类型;
            case "映射键":
            case "映射值": return 表类型;
            case "枚举名": return 文本类型;
            case "枚举序": return 数值类型;
            case "开方":
            case "绝对值":
            case "向下取整":
            case "向上取整":
            case "四舍五入":
            case "正弦":
            case "余弦":
            case "正切":
            case "最大值":
            case "最小值":
            case "随机数":
            case "命令行参数个数":
            case "读内存数值": return 数值类型;
            case "输入": return 文本类型;
            case "命令行参数": return 表类型;
            case "文本地址": return 地址类型;
            case "读内存字节":
            case "读端口字节": return 字节类型;
            case "读内存半字":
            case "读内存双字":
            case "读端口双字": return 整数类型;
            case "读内存长字": return 长整数类型;
            case "置项":
            case "置字段":
            case "置映射":
            case "断言":
            case "写内存字节":
            case "写内存半字":
            case "写内存双字":
            case "写内存长字":
            case "写内存数值":
            case "写端口字节":
            case "写端口双字":
            case "内存屏障":
            case "细化校验": return 空类型;
            default: return 任意类型;
        }
    }
}
