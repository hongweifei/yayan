module 前端.语法.函数解析;

import std.algorithm.searching : canFind;
import std.array : join;
import std.conv : to;
import std.string : split;

import 公共.诊断 : 语法错误;
import 前端.词法.词法单元 : 词, 词类;
import 语言.内置 : 是内置函数;

/// 函数登记、函数名读取与跨模块函数引用解析。
mixin template 函数引用解析()
{
    /// 当前模块内函数的完整键。根模块没有命名空间，键就是裸函数名。
    protected string 本地函数键(string 名)
    {
        return 命名空间.length > 0 ? 命名空间 ~ "·" ~ 名 : 名;
    }

    protected void 加可见函数(string 名, string 键)
    {
        if (名 in 可见函数)
        {
            if (可见函数[名].canFind(键))
                return;
        }
        可见函数[名] ~= 键;
    }

    protected bool 是用户函数(string 名)
    {
        if (上下文.符号.函数(本地函数键(名)) > 0)
            return true;
        if (名 in 可见函数 && 可见函数[名].length > 0)
            return true;
        auto 规范名 = 语言.规范标准名(名);
        if (规范名 != 名)
        {
            if (上下文.符号.函数(本地函数键(规范名)) > 0)
                return true;
            if (规范名 in 可见函数 && 可见函数[规范名].length > 0)
                return true;
        }
        return false;
    }

    protected bool 是内置函数名(string 名)
    {
        return 是内置函数(语言.规范标准名(名));
    }

    protected bool 是已知函数(string 名)
    {
        return 是用户函数(名) || 是内置函数名(名);
    }

    protected int 登记函数(string 名, int 行, int 列, int 参数个数, bool 可失败 = false)
    {
        auto 键 = 本地函数键(名);
        auto 已有 = 上下文.符号.函数(键);
        if (已有 > 0)
        {
            if (!上下文.符号.是预登记(已有))
                语法错误(行, 列, "函数“" ~ 名 ~ "”已经定义。", "Y3002");
            上下文.符号.确认登记(已有, 参数个数, 行, 列, 可失败);
            加可见函数(名, 键);
            词法.登记名(名);
            return 已有;
        }
        if (命名空间.length == 0 && 是内置函数名(名))
            语法错误(行, 列, "函数名“" ~ 名 ~ "”与内置函数冲突。", "Y3002");
        foreach (域; 变量域)
        {
            if (名 in 域)
                语法错误(行, 列, "函数名“" ~ 名 ~ "”与已声明的变量同名。", "Y3002");
        }
        auto 编号 = 上下文.符号.添加函数(名, 键, 参数个数, 行, 列);
        上下文.符号.设可失败(编号, 可失败);
        加可见函数(名, 键);
        词法.登记名(名);
        return 编号;
    }

    protected void 检查实参(string 显示名, string 函数键, int 个数, int 行, int 列)
    {
        auto 编号 = 上下文.符号.函数(函数键);
        if (编号 > 0)
        {
            int 应 = 上下文.符号.取(编号).参数个数;
            if (应 != 个数)
                记录诊断(行, 列, "函数“" ~ 显示名 ~ "”需要 " ~ to!string(应) ~ " 个实参，却得到 " ~
                    to!string(个数) ~ " 个。");
        }
    }

    /// 返回已登记函数的参数个数；内置函数由类型检查阶段检查，这里返回负一。
    protected int 函数参数个数(string 函数键)
    {
        auto 编号 = 上下文.符号.函数(函数键);
        return 编号 > 0 ? 上下文.符号.取(编号).参数个数 : -1;
    }

    /// 读取函数名。函数名前面可以有模块命名空间，各段用“·”连接。
    protected string 读函数名(string 缺失消息)
    {
        auto 首 = 看();
        bool 首可 = 首.类 == 词类.标识 ||
            (首.类 == 词类.关键字 && 看(1).类 == 词类.标点 && 看(1).文 == "·");
        if (!首可)
            语法错误(首.行, 首.列, 缺失消息);

        string 名 = 取().文;
        while (遇标("·"))
        {
            auto 点 = 取();
            auto 后 = 看();
            bool 后是末段 = !(看(1).类 == 词类.标点 && 看(1).文 == "·");
            bool 后可 = 后.类 == 词类.标识 || (后.类 == 词类.关键字 && !后是末段);
            if (!后可)
                语法错误(点.行, 点.列, "“·”之后应写名称。");
            名 ~= "·" ~ 取().文;
        }
        return 名;
    }

    /// 把源级函数名解析为完整函数键。裸名在当前模块与可见模块中查找。
    /// 标准库与内置函数的本地写法在查找时映射为中文规范名；标准库调用以规范
    /// 函数键交给后端，调用节点保留源级名称供诊断，内置函数别名同步为规范名。
    /// 记录为假时只做探测，不写诊断；动宾句靠它判断句首名称是否为可用谓语。
    protected string 解析函数引用(ref string 名, int 行, int 列, ref bool 名称已诊断,
        bool 记录 = true)
    {
        名称已诊断 = false;
        if (名.canFind("·"))
        {
            auto 段 = 名.split("·");
            auto 末段 = 段[$ - 1];
            auto 源前缀 = 段[0 .. $ - 1].join("·");

            string 规范前缀;
            if (源前缀 in 可见命名空间)
                规范前缀 = 可见命名空间[源前缀];
            else
            {
                string[] 规范段;
                foreach (s; 段[0 .. $ - 1])
                    规范段 ~= 语言.规范模块名(s);
                auto 译前缀 = 规范段.join("·");
                if (译前缀 in 可见命名空间)
                    规范前缀 = 可见命名空间[译前缀];
            }
            if (规范前缀.length == 0)
            {
                if (记录)
                    记录诊断(行, 列, "没有名为“" ~ 名 ~ "”的函数。");
                名称已诊断 = true;
                return "";
            }

            auto 键 = 规范前缀.length > 0 ? 规范前缀 ~ "·" ~ 末段 : 末段;
            if (名称公开(规范前缀, 末段) && 上下文.符号.函数(键) > 0)
                return 键;

            auto 规范函数 = 语言.规范标准名(末段);
            if (规范函数 != 末段)
            {
                键 = 规范前缀.length > 0 ? 规范前缀 ~ "·" ~ 规范函数 : 规范函数;
                if (名称公开(规范前缀, 规范函数) && 上下文.符号.函数(键) > 0)
                    return 键;
            }
            if (记录)
                记录诊断(行, 列, "没有名为“" ~ 名 ~ "”的函数。");
            名称已诊断 = true;
            return "";
        }

        auto 本地 = 本地函数键(名);
        if (上下文.符号.函数(本地) > 0)
            return 本地;
        if (名 in 可见函数)
        {
            auto 候选 = 可见函数[名];
            if (候选.length == 1)
                return 候选[0];
            if (候选.length > 1)
            {
                if (记录)
                    报歧义(名, 候选, 行, 列);
                名称已诊断 = true;
                return "";
            }
        }

        auto 规范名 = 语言.规范标准名(名);
        if (规范名 != 名)
        {
            auto 规范本地 = 本地函数键(规范名);
            if (上下文.符号.函数(规范本地) > 0)
                return 规范本地;
            if (规范名 in 可见函数)
            {
                auto 候选 = 可见函数[规范名];
                if (候选.length == 1)
                    return 候选[0];
                if (候选.length > 1)
                {
                    if (记录)
                        报歧义(规范名, 候选, 行, 列);
                    名称已诊断 = true;
                    return "";
                }
            }
            if (是内置函数(规范名))
            {
                名 = 规范名;
                return "";
            }
        }

        if (是内置函数(名))
            return "";
        if (记录)
            记录诊断(行, 列, "没有名为“" ~ 名 ~ "”的函数。");
        名称已诊断 = true;
        return "";
    }

    private void 报歧义(string 名, string[] 候选, int 行, int 列)
    {
        string 列表;
        foreach (i, 键; 候选)
        {
            if (i > 0)
                列表 ~= "、";
            列表 ~= 键;
        }
        记录诊断(行, 列, "函数“" ~ 名 ~ "”在多个模块中定义：" ~ 列表 ~ "。请写完整限定名。");
    }
}
