module 前端.语法.基础;

import std.algorithm.searching : canFind;
import std.array : join;
import std.conv : to;
import std.string : split;

import 基础.诊断;
import 前端.词法.词法单元;
import 前端.词法.扫描器;
import 前端.语言.配置;
import 前端.语言.目录;
import 前端.语法.编译状态;
import 前端.语义.符号表 : 符号表, 符号种类;
import 语言.内置;

/// 词流、作用域与名称登记的共享状态。各分析层按职责继承本类。
class 分析基础
{
    protected 词法器 词法;
    protected 语言配置 语言;
    protected 词[] 缓冲;
    protected int[string][] 变量域;
    protected 编译上下文 上下文;
    protected string[] 导入链;
    protected string 文件;
    protected string 命名空间;
    /// 当前模块可见的裸函数名到函数键的映射。同名函数可以对应多个键。
    protected string[][string] 可见函数;
    /// 当前模块可见的模块命名空间。导入名与别名只在本模块内有效。
    protected string[string] 可见命名空间;
    protected int 函数深度;
    protected int 循环深度;
    /// 最近一次收句使用的结束符。语句组据此判断分号、逗号之后是否继续。
    protected string 上一结束符;

    this(string 文本, string 文件, 编译上下文 上下文, string[] 导入链,
        string 命名空间 = "", 语言配置 语言 = 语言配置.init)
    {
        auto 配置 = 语言;
        if (配置.名.length == 0)
            配置 = 上下文.语言;
        if (配置.名.length == 0)
            配置 = 取语言配置("中文");
        this.语言 = 配置;
        this.词法 = new 词法器(文本, 配置);
        this.文件 = 文件;
        this.上下文 = 上下文;
        if (this.上下文.符号 is null)
            this.上下文.符号 = new 符号表;
        this.导入链 = 导入链;
        this.命名空间 = 命名空间;
        if (命名空间.length > 0)
        {
            可见命名空间[命名空间] = 命名空间;
            foreach (段; 命名空间.split("·"))
            {
                if (!(段 in 词法.关键字))
                    词法.登记名(段);
            }
        }
    }

    // 词流

    protected 词 看(int k = 0)
    {
        while (缓冲.length <= k)
            缓冲 ~= 词法.取词();
        return 缓冲[k];
    }

    protected 词 取()
    {
        auto w = 看(0);
        缓冲 = 缓冲[1 .. $];
        return w;
    }

    protected bool 遇(string 键)
    {
        auto w = 看();
        return w.类 == 词类.关键字 && w.键 == 键;
    }

    protected bool 遇标(string 文)
    {
        auto w = 看();
        return w.类 == 词类.标点 && w.文 == 文;
    }

    protected bool 遇结束()
    {
        return 看().类 == 词类.结束;
    }

    protected void 期待(string 键, string 消息)
    {
        if (!遇(键))
            抛错(看().行, 看().列, 消息);
        取();
    }

    protected void 期待标(string 文, string 消息)
    {
        if (!遇标(文))
            抛错(看().行, 看().列, 消息);
        取();
    }

    /// 判断一个词是否直接结束句子。逗号还取决于后面的词。
    protected bool 是句末(词 w)
    {
        return w.类 == 词类.标点 &&
            (w.文 == "。" || w.文 == "？" || w.文 == "！" || w.文 == "；");
    }

    /// 判断一个词是否关闭当前语句组。
    protected bool 是组末(词 w)
    {
        return w.类 == 词类.标点 &&
            (w.文 == "。" || w.文 == "？" || w.文 == "！");
    }

    /// 结束一个语句。句号、问号、叹号与分号都可以结束当前语句；
    /// 逗号在后续词开始一条语句时作为同组语句的分隔。
    protected 词 结束句()
    {
        if (是句末(看()))
        {
            auto w = 取();
            上一结束符 = w.文;
            return w;
        }
        if (遇标("，") && (是语句开头(看(1)) || 是连接词起句(看(1), 看(2))))
        {
            auto w = 取();
            上一结束符 = w.文;
            return w;
        }
        抛错(看().行, 看().列, "语句应以“。”“？”“！”或“；”结束。");
        return 词.init;
    }

    protected bool 是语句开头(词 w)
    {
        if (w.类 != 词类.关键字)
            return false;
        switch (w.键)
        {
            case "否则":
            case "设":
            case "令":
            case "输出":
            case "如果":
            case "当":
            case "对":
            case "返回":
            case "跳出":
            case "继续":
                return true;
            default:
                return false;
        }
    }

    /// 判断两个相邻词是否构成语句开头的篇章连接词。
    protected bool 是连接词起句(词 首, 词 次)
    {
        return 首.类 == 词类.标识 && 词法.是连接词(首.文) &&
               次.类 == 词类.标点 && 次.文 == "，";
    }

    /// 跳过语句开头的篇章连接词。连接词后必须紧跟逗号，
    /// 它只影响阅读，不进入语法树。
    protected void 跳过连接词()
    {
        while (看().类 == 词类.标识 && 词法.是连接词(看().文) &&
               是连接词起句(看(), 看(1)))
        {
            取();
            取();
        }
    }

    // 作用域

    protected void 入域()
    {
        int[string] 域;
        变量域 ~= 域;
    }

    protected void 出域()
    {
        变量域 = 变量域[0 .. $ - 1];
    }

    protected int 查变量符号(string 名)
    {
        foreach_reverse (域; 变量域)
            if (名 in 域)
                return 域[名];
        return 0;
    }

    protected int 声明变量(string 名, string 类型, int 行, int 列,
        符号种类 种类 = 符号种类.局部变量)
    {
        if (变量域.length == 0)
            抛错(行, 列, "内部错误：缺少作用域。");
        if (名 in 变量域[$ - 1])
            抛错(行, 列, "名称“" ~ 名 ~ "”在同一作用域内重复声明。");
        if (是用户函数(名))
            抛错(行, 列, "名称“" ~ 名 ~ "”与已定义的函数同名。");
        auto 实际种类 = 种类;
        if (种类 == 符号种类.局部变量 && 变量域.length == 1)
            实际种类 = 符号种类.全局变量;
        auto 编号 = 上下文.符号.添加变量(名, 类型, 实际种类, 行, 列);
        变量域[$ - 1][名] = 编号;
        词法.登记名(名);
        return 编号;
    }

    /// 函数参数在符号表中保留“参数”种类，区别于普通局部变量。
    protected int 声明参数(string 名, string 类型, int 行, int 列)
    {
        return 声明变量(名, 类型, 行, 列, 符号种类.参数);
    }

    /// 循环变量在符号表中保留“循环变量”种类。
    protected int 声明循环变量(string 名, string 类型, int 行, int 列)
    {
        return 声明变量(名, 类型, 行, 列, 符号种类.循环变量);
    }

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

    protected int 登记函数(string 名, int 行, int 列, int 参数个数)
    {
        auto 键 = 本地函数键(名);
        if (上下文.符号.函数(键) > 0)
            抛错(行, 列, "函数“" ~ 名 ~ "”已经定义。");
        if (是内置函数名(名))
            抛错(行, 列, "函数名“" ~ 名 ~ "”与内置函数冲突。");
        foreach (域; 变量域)
        {
            if (名 in 域)
                抛错(行, 列, "函数名“" ~ 名 ~ "”与已声明的变量同名。");
        }
        auto 编号 = 上下文.符号.添加函数(名, 键, 参数个数, 行, 列);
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
                抛错(行, 列, "函数“" ~ 显示名 ~ "”需要 " ~ to!string(应) ~ " 个实参，却得到 " ~
                    to!string(个数) ~ " 个。");
        }
    }

    /// 读取函数名。函数名前面可以有模块命名空间，各段用“·”连接。
    protected string 读函数名(string 缺失消息)
    {
        auto 首 = 看();
        bool 首可 = 首.类 == 词类.标识 ||
            (首.类 == 词类.关键字 && 看(1).类 == 词类.标点 && 看(1).文 == "·");
        if (!首可)
            抛错(首.行, 首.列, 缺失消息);

        string 名 = 取().文;
        while (遇标("·"))
        {
            auto 点 = 取();
            auto 后 = 看();
            bool 后是末段 = !(看(1).类 == 词类.标点 && 看(1).文 == "·");
            bool 后可 = 后.类 == 词类.标识 || (后.类 == 词类.关键字 && !后是末段);
            if (!后可)
                抛错(点.行, 点.列, "“·”之后应写名称。");
            名 ~= "·" ~ 取().文;
        }
        return 名;
    }

    /// 把源级函数名解析为完整函数键。裸名在当前模块与可见模块中查找。
    /// 标准库与内置函数的本地写法在查找时映射为中文规范名；标准库调用以规范
    /// 函数键交给后端，调用节点保留源级名称供诊断，内置函数别名同步为规范名。
    protected string 解析函数引用(ref string 名, int 行, int 列)
    {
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
                抛错(行, 列, "没有名为“" ~ 名 ~ "”的函数。");

            auto 键 = 规范前缀.length > 0 ? 规范前缀 ~ "·" ~ 末段 : 末段;
            if (上下文.符号.函数(键) > 0)
                return 键;

            auto 规范函数 = 语言.规范标准名(末段);
            if (规范函数 != 末段)
            {
                键 = 规范前缀.length > 0 ? 规范前缀 ~ "·" ~ 规范函数 : 规范函数;
                if (上下文.符号.函数(键) > 0)
                    return 键;
            }
            抛错(行, 列, "没有名为“" ~ 名 ~ "”的函数。");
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
                报歧义(名, 候选, 行, 列);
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
                    报歧义(规范名, 候选, 行, 列);
            }
            if (是内置函数(规范名))
            {
                名 = 规范名;
                return "";
            }
        }

        if (是内置函数(名))
            return "";
        抛错(行, 列, "没有名为“" ~ 名 ~ "”的函数。");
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
        抛错(行, 列, "函数“" ~ 名 ~ "”在多个模块中定义：" ~ 列表 ~ "。请写完整限定名。");
    }

    /// 判断名称之后是否紧跟“（类型）”形式的类型标注。调用前词法缓冲区应为空。
    protected bool 有括号类型标注()
    {
        if (缓冲.length != 0)
            抛错(缓冲[0].行, 缓冲[0].列, "内部错误：读取类型标注前有多余的预读词。");
        return 词法.有括号类型标注();
    }

    /// 读取“（类型）”形式的类型标注。调用前应确认名称之后紧跟左圆括号。
    protected string 读括号类型标注()
    {
        if (缓冲.length != 0)
            抛错(缓冲[0].行, 缓冲[0].列, "内部错误：读取类型标注前有多余的预读词。");
        return 词法.读取括号类型标注();
    }

    /// 读取名称。若当前已有预读词，先回退到它的起点。
    protected string 取名称(string[] 终止, bool 止于数字 = false)
    {
        if (缓冲.length > 0)
        {
            auto w = 缓冲[0];
            缓冲.length = 0;
            词法.复位(w.起, w.行, w.列);
        }
        return 词法.读取名称(终止, 止于数字);
    }
}
