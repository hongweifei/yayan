module 前端.类型.细化求值;

import std.conv : to;
import std.math : fmod, pow, trunc;

import 前端.编译状态 : 编译上下文;
import 前端.语义.符号表 : 记录定义;
import 语言.类型 : 映射类型;
import 语言.语法树;

/// 编译期求值遇到无法处理的写法。调用方把它转成带位置的类型诊断。
class 细化求值异常 : Exception
{
    this(string 说明)
    {
        super(说明);
    }
}

/// 编译期校验用的值。种类：0 数，1 真伪，2 文，3 表，4 记录，5 枚举，6 映射。
/// 整数族保留整数语义，取余与除法向零截断。
struct 细化值
{
    int 种类;
    bool 整数;
    double 数;
    long 整数数;
    bool 真伪;
    string 文;
    /// 表与记录的字段值、枚举的载荷、映射的键值对（键值交替）。
    细化值[] 元素;
    string 记录名;
    string 枚举名;
    string 案例名;
    int 案例序;

    static 细化值 造数值(double 值)
    {
        细化值 v;
        v.种类 = 0;
        v.数 = 值;
        return v;
    }

    static 细化值 造整数(long 值)
    {
        细化值 v;
        v.种类 = 0;
        v.整数 = true;
        v.整数数 = 值;
        return v;
    }

    static 细化值 造真伪(bool 值)
    {
        细化值 v;
        v.种类 = 1;
        v.真伪 = 值;
        return v;
    }

    static 细化值 造文本(string 值)
    {
        细化值 v;
        v.种类 = 2;
        v.文 = 值;
        return v;
    }

    static 细化值 造表(细化值[] 元素)
    {
        细化值 v;
        v.种类 = 3;
        v.元素 = 元素;
        return v;
    }

    static 细化值 造记录(string 记录名, 细化值[] 字段)
    {
        细化值 v;
        v.种类 = 4;
        v.记录名 = 记录名;
        v.元素 = 字段;
        return v;
    }

    static 细化值 造枚举(string 枚举名, string 案例名, int 案例序, 细化值[] 载荷)
    {
        细化值 v;
        v.种类 = 5;
        v.枚举名 = 枚举名;
        v.案例名 = 案例名;
        v.案例序 = 案例序;
        v.元素 = 载荷;
        return v;
    }

    static 细化值 造映射(细化值[] 键值)
    {
        细化值 v;
        v.种类 = 6;
        v.元素 = 键值;
        return v;
    }

    bool 是数值() const
    {
        return 种类 == 0;
    }

    bool 是文本() const
    {
        return 种类 == 2;
    }
}

/// 在编译期执行校验程序。校验程序是细化类型定义里的语句组，
/// 受事值绑定为甲，可以声明自己的局部数据。
class 细化求值器
{
    private 节点[string] 函数表;
    private 编译上下文 上下文;
    private int 深度;
    private long 步数;

    this(编译上下文 上下文)
    {
        this.上下文 = 上下文;
        foreach (文件, 函数集; 上下文.模块函数集)
        {
            foreach (f; 函数集)
            {
                if (f.类 == 节点类.函数定义 && f.函数键.length > 0)
                    函数表[f.函数键] = f;
            }
        }
    }

    /// 用字面量实参执行校验函数。编译时校验只接受字面量。
    bool 校验字面量(string 函数键, ref 节点 值)
    {
        细化值[string] 空环境;
        auto 实参 = 字面量值(值, 空环境);
        return 校验(函数键, 实参);
    }

    /// 把字面量转换为编译期值。聚合字面量按元素顺序递归求值。
    private 细化值 字面量值(ref 节点 n, 细化值[string] 环境)
    {
        switch (n.类)
        {
            case 节点类.字面数:
                return n.有整数值 ? 细化值.造整数(cast(long) n.整数值) : 细化值.造数值(n.数);
            case 节点类.字面文:
                return 细化值.造文本(n.文);
            case 节点类.字面真伪:
                return 细化值.造真伪(n.布尔);
            case 节点类.表字面:
                return 求表字面(n, 环境, true);
            case 节点类.枚举字面:
                return 求枚举字面(n, 环境, true);
            case 节点类.细化校验:
                return 字面量值(n.子[0], 环境);
            case 节点类.一元:
            {
                auto 值 = 字面量值(n.子[0], 环境);
                if (n.名 == "负")
                {
                    if (!值.是数值())
                        throw new 细化求值异常("“负”需要数。");
                    return 值.整数 ? 细化值.造整数(-值.整数数) : 细化值.造数值(-值.数);
                }
                if (n.名 == "取反")
                {
                    if (!值.是数值() || !值.整数)
                        throw new 细化求值异常("“取反”需要整数。");
                    return 细化值.造整数(~值.整数数);
                }
                if (n.名 == "非")
                    return 细化值.造真伪(!真伪(值));
                throw new 细化求值异常("编译时校验要求字面量实参。");
            }
            case 节点类.二元:
            {
                if (n.名 == "且" || n.名 == "或")
                {
                    auto 左 = 真伪(字面量值(n.子[0], 环境));
                    if (n.名 == "且" && !左)
                        return 细化值.造真伪(false);
                    if (n.名 == "或" && 左)
                        return 细化值.造真伪(true);
                    return 细化值.造真伪(真伪(字面量值(n.子[1], 环境)));
                }
                return 二元结果(n.名, 字面量值(n.子[0], 环境),
                    字面量值(n.子[1], 环境));
            }
            case 节点类.名称:
                if (n.名 !in 环境)
                    throw new 细化求值异常("编译时校验要求字面量实参。");
                return 环境[n.名];
            default:
                throw new 细化求值异常("编译时校验要求字面量实参。");
        }
    }

    /// 表、记录与映射字面量：子节点按顺序求值。
    private 细化值 求表字面(ref 节点 n, 细化值[string] 环境, bool 仅字面量)
    {
        细化值[] 元素;
        foreach (子; n.子)
            元素 ~= 仅字面量 ? 字面量值(子, 环境) : 求值表达式(子, 环境);
        if (n.名 == 映射类型)
            return 细化值.造映射(元素);
        if (n.类型.length > 0)
            return 细化值.造记录(n.类型, 元素);
        return 细化值.造表(元素);
    }

    /// 枚举字面量：案例与载荷。
    private 细化值 求枚举字面(ref 节点 n, 细化值[string] 环境, bool 仅字面量)
    {
        细化值[] 载荷;
        foreach (子; n.子)
            载荷 ~= 仅字面量 ? 字面量值(子, 环境) : 求值表达式(子, 环境);
        return 细化值.造枚举(n.类型, n.文, cast(int) n.数, 载荷);
    }

    /// 以实参执行校验函数，返回真伪。
    bool 校验(string 函数键, 细化值 实参)
    {
        深度 = 0;
        步数 = 0;
        细化值[string] 环境;
        auto 值 = 调用函数(函数键, [实参], 环境);
        if (值.种类 != 1)
            throw new 细化求值异常("校验程序应返回真伪。");
        return 值.真伪;
    }

    private 细化值 调用函数(string 函数键, 细化值[] 实参, 细化值[string] 环境)
    {
        if (函数键 !in 函数表)
            throw new 细化求值异常("找不到校验程序。");
        auto 函数 = 函数表[函数键];
        if (函数.名表.length != 实参.length)
            throw new 细化求值异常("校验程序的受事个数不符。");
        if (函数.子.length == 0)
            throw new 细化求值异常("校验程序没有函数体。");
        ++深度;
        if (深度 > 256)
            throw new 细化求值异常("校验程序的递归过深。");
        细化值[string] 内层;
        foreach (i, 名; 函数.名表)
            内层[名] = 实参[i];
        细化值 结果;
        执行块(函数.子[0], 内层, 结果);
        --深度;
        return 结果;
    }

    private enum 流向
    {
        正常,
        返回,
        跳出,
        继续
    }

    private 流向 执行块(ref 节点 块, ref 细化值[string] 环境, out 细化值 结果)
    {
        if (块.类 == 节点类.语句组)
        {
            foreach (子; 块.子)
            {
                auto 流 = 执行语句(子, 环境, 结果);
                if (流 != 流向.正常)
                    return 流;
            }
            return 流向.正常;
        }
        return 执行语句(块, 环境, 结果);
    }

    private 流向 执行语句(ref 节点 n, ref 细化值[string] 环境, out 细化值 结果)
    {
        计数();
        switch (n.类)
        {
            case 节点类.声明:
            case 节点类.赋值:
                if (n.子.length > 0)
                    环境[n.名] = 求值表达式(n.子[0], 环境);
                else
                    环境[n.名] = 细化值.造真伪(false);
                return 流向.正常;
            case 节点类.返回:
                结果 = n.子.length > 0 ? 求值表达式(n.子[0], 环境) : 细化值.造真伪(false);
                return 流向.返回;
            case 节点类.条件:
                if (真伪(求值表达式(n.子[0], 环境)))
                    return 执行块(n.子[1], 环境, 结果);
                if (n.子.length > 2)
                    return 执行块(n.子[2], 环境, 结果);
                return 流向.正常;
            case 节点类.当循环:
                while (真伪(求值表达式(n.子[0], 环境)))
                {
                    计数();
                    auto 流 = 执行块(n.子[1], 环境, 结果);
                    if (流 == 流向.返回)
                        return 流;
                    if (流 == 流向.跳出)
                        break;
                }
                return 流向.正常;
            case 节点类.计数循环:
            {
                auto 起 = 取整(求值表达式(n.子[0], 环境));
                auto 止 = 取整(求值表达式(n.子[1], 环境));
                for (long i = 起; i <= 止; ++i)
                {
                    计数();
                    环境[n.名] = 细化值.造整数(i);
                    auto 流 = 执行块(n.子[2], 环境, 结果);
                    if (流 == 流向.返回)
                        return 流;
                    if (流 == 流向.跳出)
                        break;
                }
                return 流向.正常;
            }
            case 节点类.跳出:
                return 流向.跳出;
            case 节点类.继续:
                return 流向.继续;
            case 节点类.表达式语句:
                求值表达式(n.子[0], 环境);
                return 流向.正常;
            default:
                throw new 细化求值异常("校验程序含有编译期不能执行的语句。");
        }
    }

    private void 计数()
    {
        ++步数;
        if (步数 > 100_000_000)
            throw new 细化求值异常("校验程序的执行步数过多。");
    }

    private 细化值 求值表达式(ref 节点 n, 细化值[string] 环境)
    {
        switch (n.类)
        {
            case 节点类.字面数:
                return n.有整数值 ? 细化值.造整数(cast(long) n.整数值) : 细化值.造数值(n.数);
            case 节点类.字面文:
                return 细化值.造文本(n.文);
            case 节点类.字面真伪:
                return 细化值.造真伪(n.布尔);
            case 节点类.名称:
                if (n.名 !in 环境)
                    throw new 细化求值异常("校验程序引用了未知名称“" ~ n.名 ~ "”。");
                return 环境[n.名];
            case 节点类.一元:
                return 求一元(n, 环境);
            case 节点类.二元:
                return 求二元(n, 环境);
            case 节点类.表字面:
                return 求表字面(n, 环境, false);
            case 节点类.枚举字面:
                return 求枚举字面(n, 环境, false);
            case 节点类.细化校验:
                return 求值表达式(n.子[0], 环境);
            case 节点类.调用:
                return 求调用(n, 环境);
            default:
                throw new 细化求值异常("校验程序含有编译期不能求值的成分。");
        }
    }

    private 细化值 求一元(ref 节点 n, 细化值[string] 环境)
    {
        auto 值 = 求值表达式(n.子[0], 环境);
        if (n.名 == "负")
        {
            if (!值.是数值())
                throw new 细化求值异常("“负”需要数。");
            return 值.整数 ? 细化值.造整数(-值.整数数) : 细化值.造数值(-值.数);
        }
        if (n.名 == "非")
            return 细化值.造真伪(!真伪(值));
        throw new 细化求值异常("校验程序含有编译期不能求值的运算“" ~ n.名 ~ "”。");
    }

    private 细化值 求二元(ref 节点 n, 细化值[string] 环境)
    {
        if (n.名 == "且" || n.名 == "或")
        {
            auto 左 = 真伪(求值表达式(n.子[0], 环境));
            if (n.名 == "且" && !左)
                return 细化值.造真伪(false);
            if (n.名 == "或" && 左)
                return 细化值.造真伪(true);
            return 细化值.造真伪(真伪(求值表达式(n.子[1], 环境)));
        }
        auto 左 = 求值表达式(n.子[0], 环境);
        auto 右 = 求值表达式(n.子[1], 环境);
        return 二元结果(n.名, 左, 右);
    }

    private 细化值 二元结果(string 运算, 细化值 左, 细化值 右)
    {
        switch (运算)
        {
            case "加":
            case "加入":
                if (左.是文本() || 右.是文本())
                    return 细化值.造文本(文本(左) ~ 文本(右));
                return 算术(运算, 左, 右, 0);
            case "减":
                return 算术(运算, 左, 右, 1);
            case "乘":
                return 算术(运算, 左, 右, 2);
            case "除以":
                return 算术(运算, 左, 右, 3);
            case "除":
                return 算术(运算, 右, 左, 3);
            case "余":
                return 算术(运算, 左, 右, 4);
            case "幂":
                return 细化值.造数值(pow(取数值(左), 取数值(右)));
            case "大于":
                return 细化值.造真伪(比较(左, 右) > 0);
            case "小于":
                return 细化值.造真伪(比较(左, 右) < 0);
            case "大于等于":
                return 细化值.造真伪(比较(左, 右) >= 0);
            case "小于等于":
                return 细化值.造真伪(比较(左, 右) <= 0);
            case "等于":
                return 细化值.造真伪(相等(左, 右));
            case "不等于":
                return 细化值.造真伪(!相等(左, 右));
            default:
                throw new 细化求值异常("校验程序含有编译期不能求值的运算“" ~ 运算 ~ "”。");
        }
    }

    /// 整数与整数按整数语义计算，其余按双精度计算。
    private 细化值 算术(string 运算, 细化值 左, 细化值 右, int 种类)
    {
        if (左.是数值() && 右.是数值() && 左.整数 && 右.整数)
        {
            auto a = 左.整数数;
            auto b = 右.整数数;
            final switch (种类)
            {
                case 0: return 细化值.造整数(a + b);
                case 1: return 细化值.造整数(a - b);
                case 2: return 细化值.造整数(a * b);
                case 3:
                    if (b == 0)
                        throw new 细化求值异常("校验程序出现除数为零。");
                    return 细化值.造整数(a / b);
                case 4:
                    if (b == 0)
                        throw new 细化求值异常("校验程序出现除数为零。");
                    return 细化值.造整数(a % b);
            }
        }
        auto a = 取数值(左);
        auto b = 取数值(右);
        final switch (种类)
        {
            case 0: return 细化值.造数值(a + b);
            case 1: return 细化值.造数值(a - b);
            case 2: return 细化值.造数值(a * b);
            case 3:
                if (b == 0)
                    throw new 细化求值异常("校验程序出现除数为零。");
                return 细化值.造数值(trunc(a / b));
            case 4:
                if (b == 0)
                    throw new 细化求值异常("校验程序出现除数为零。");
                return 细化值.造数值(fmod(a, b));
        }
    }

    private 细化值 求调用(ref 节点 n, 细化值[string] 环境)
    {
        细化值[] 实参;
        foreach (子; n.子)
            实参 ~= 求值表达式(子, 环境);
        if (n.函数键 in 函数表)
            return 调用函数(n.函数键, 实参, 环境);
        return 内置调用(n, 实参);
    }

    /// 编译期可求值的内置函数。表、记录、映射与枚举按值参与判定。
    private 细化值 内置调用(ref 节点 n, 细化值[] 实参)
    {
        switch (n.名)
        {
            case "长度":
                if (实参.length == 1 && 实参[0].是文本())
                    return 细化值.造整数(cast(long) 实参[0].文.length);
                if (实参.length == 1 && 实参[0].种类 == 3)
                    return 细化值.造整数(cast(long) 实参[0].元素.length);
                if (实参.length == 1 && 实参[0].种类 == 6)
                    return 细化值.造整数(cast(long) (实参[0].元素.length / 2));
                break;
            case "项":
                if (实参.length == 2 && 实参[0].种类 == 3)
                {
                    auto 位 = 取整(实参[1]);
                    if (位 < 1 || 位 > 实参[0].元素.length)
                        throw new 细化求值异常("表序号越界。");
                    return 实参[0].元素[cast(size_t) (位 - 1)];
                }
                break;
            case "取字段":
                if (实参.length == 2 && 实参[0].种类 == 4)
                {
                    auto 字段 = 文本(实参[1]);
                    int 位 = n.字段序号 > 0 ? n.字段序号 - 1 : 字段位置(实参[0].记录名, 字段);
                    if (位 < 0 || 位 >= 实参[0].元素.length)
                        throw new 细化求值异常("记录没有字段“" ~ 字段 ~ "”。");
                    return 实参[0].元素[cast(size_t) 位];
                }
                break;
            case "取载荷":
                if (实参.length == 2 && 实参[0].种类 == 5)
                {
                    auto 字段 = 文本(实参[1]);
                    auto 案例位 = cast(int) n.数;
                    if (案例位 > 0 && 实参[0].案例序 != 案例位)
                        throw new 细化求值异常("案例“" ~ 实参[0].案例名 ~
                            "”没有载荷“" ~ 字段 ~ "”。");
                    int 位 = n.字段序号 > 0 ? n.字段序号 - 1 : -1;
                    if (位 < 0 || 位 >= 实参[0].元素.length)
                        throw new 细化求值异常("枚举案例“" ~ 实参[0].案例名 ~
                            "”没有载荷“" ~ 字段 ~ "”。");
                    return 实参[0].元素[cast(size_t) 位];
                }
                break;
            case "枚举名":
                if (实参.length == 1 && 实参[0].种类 == 5)
                    return 细化值.造文本(实参[0].案例名);
                break;
            case "枚举序":
                if (实参.length == 1 && 实参[0].种类 == 5)
                    return 细化值.造整数(实参[0].案例序);
                break;
            case "类型":
                if (实参.length == 1)
                    return 细化值.造文本(类型名(实参[0]));
                break;
            case "取映射":
                if (实参.length == 2 && 实参[0].种类 == 6)
                {
                    auto 位 = 映射位置(实参[0], 实参[1]);
                    if (位 < 0)
                        throw new 细化求值异常("映射中不存在该键。");
                    return 实参[0].元素[cast(size_t) (位 * 2 + 1)];
                }
                break;
            case "映射含键":
                if (实参.length == 2 && 实参[0].种类 == 6)
                    return 细化值.造真伪(映射位置(实参[0], 实参[1]) >= 0);
                break;
            case "映射键":
            case "映射值":
                if (实参.length == 1 && 实参[0].种类 == 6)
                {
                    细化值[] 结果;
                    for (size_t i = n.名 == "映射键" ? 0 : 1; i < 实参[0].元素.length; i += 2)
                        结果 ~= 实参[0].元素[i];
                    return 细化值.造表(结果);
                }
                break;
            case "文本":
                if (实参.length == 1)
                    return 细化值.造文本(文本(实参[0]));
                break;
            case "数值":
                if (实参.length == 1 && 实参[0].是数值())
                    return 细化值.造数值(取数值(实参[0]));
                break;
            case "整数":
            case "三十二位有符号整数":
                if (实参.length == 1)
                    return 细化值.造整数(取整(实参[0]));
                break;
            case "长整数":
            case "六十四位有符号整数":
                if (实参.length == 1 && 实参[0].是数值())
                {
                    if (实参[0].整数)
                        return 实参[0];
                    return 细化值.造整数(cast(long) 取数值(实参[0]));
                }
                break;
            default:
                break;
        }
        throw new 细化求值异常("校验程序调用了编译期不能求值的函数“" ~ n.名 ~ "”。");
    }

    /// 记录字段在定义中的位置。
    private int 字段位置(string 记录名, string 字段)
    {
        记录定义 定义;
        if (!上下文.符号.取记录(记录名, 定义))
            return -1;
        foreach (i, 名; 定义.字段名)
        {
            if (名 == 字段)
                return cast(int) i;
        }
        return -1;
    }

    /// 映射按键找位置，键值成对存放。
    private int 映射位置(细化值 映射, 细化值 键)
    {
        for (size_t i = 0; i + 1 < 映射.元素.length; i += 2)
        {
            if (相等(映射.元素[i], 键))
                return cast(int) (i / 2);
        }
        return -1;
    }

    /// 运行期类型名，与运行库的显示一致。
    private string 类型名(细化值 值)
    {
        switch (值.种类)
        {
            case 0:
                return 值.整数 ? "整数" : "数值";
            case 1:
                return "真伪";
            case 2:
                return "文本";
            case 4:
                return 值.记录名.length > 0 ? 值.记录名 : "记录";
            case 5:
                return 值.枚举名.length > 0 ? 值.枚举名 : "枚举";
            case 6:
                return "映射";
            default:
                return "表";
        }
    }

    /// 结构化相等：标量按值比较，聚合逐项比较。
    private bool 相等(细化值 左, 细化值 右)
    {
        if (左.种类 != 右.种类)
            return false;
        final switch (左.种类)
        {
            case 0:
                if (左.整数 && 右.整数)
                    return 左.整数数 == 右.整数数;
                return 取数值(左) == 取数值(右);
            case 1:
                return 左.真伪 == 右.真伪;
            case 2:
                return 左.文 == 右.文;
            case 3:
            case 6:
                return 序列相等(左.元素, 右.元素);
            case 4:
                if (左.记录名 != 右.记录名)
                    return false;
                return 序列相等(左.元素, 右.元素);
            case 5:
                if (左.枚举名 != 右.枚举名 || 左.案例名 != 右.案例名)
                    return false;
                return 序列相等(左.元素, 右.元素);
        }
    }

    private bool 序列相等(细化值[] 左, 细化值[] 右)
    {
        if (左.length != 右.length)
            return false;
        foreach (i, 项; 左)
        {
            if (!相等(项, 右[i]))
                return false;
        }
        return true;
    }

    private bool 真伪(细化值 值)
    {
        if (值.种类 != 1)
            throw new 细化求值异常("此处需要真伪。");
        return 值.真伪;
    }

    private double 取数值(细化值 值)
    {
        if (!值.是数值())
            throw new 细化求值异常("此处需要数。");
        return 值.整数 ? cast(double) 值.整数数 : 值.数;
    }

    private long 取整(细化值 值)
    {
        if (!值.是数值())
            throw new 细化求值异常("此处需要整数。");
        return 值.整数 ? 值.整数数 : cast(long) 值.数;
    }

    private string 文本(细化值 值)
    {
        if (值.是文本())
            return 值.文;
        if (值.是数值())
            return 值.整数 ? to!string(值.整数数) : to!string(值.数);
        if (值.种类 == 1)
            return 值.真伪 ? "真" : "假";
        return 类型名(值);
    }

    private int 比较(细化值 左, 细化值 右)
    {
        if (左.是文本() || 右.是文本())
        {
            auto a = 文本(左);
            auto b = 文本(右);
            return a < b ? -1 : a > b ? 1 : 0;
        }
        if (左.整数 && 右.整数)
            return 左.整数数 < 右.整数数 ? -1 : 左.整数数 > 右.整数数 ? 1 : 0;
        auto a = 取数值(左);
        auto b = 取数值(右);
        return a < b ? -1 : a > b ? 1 : 0;
    }
}
