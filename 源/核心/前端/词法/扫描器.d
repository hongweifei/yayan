module 前端.词法.扫描器;

import std.algorithm.searching : canFind;
import std.array : appender;
import std.conv : to;
import std.format : format;

import 公共.诊断;
import 前端.词法.中文数字;
import 前端.词法.词法单元;
import 前端.语言.配置;
import 前端.语言.目录;
import 语言.内置;
import 语言.类型;

private bool 是行内空白(dchar c)
{
    return c == ' ' || c == '\t' || c == '\u3000';
}

/// 词法分析器。按语言配置切分关键字、名称、标点、字符串与数字。
class 词法器
{
    dstring 源;
    size_t 位;
    int 行 = 1;
    int 列 = 1;
    bool[string] 名词;
    string[string] 关键字;
    语言配置 配置;
    size_t 符号最大长;

    private bool 行首 = true;

    this(string 文本)
    {
        this(文本, 取语言配置("中文"));
    }

    this(string 文本, 语言配置 配置)
    {
        this.源 = 文本.to!(dstring);
        if (this.源.length > 0 && this.源[0] == '\uFEFF')
            this.源 = this.源[1 .. $];
        this.配置 = 配置;
        this.关键字 = 配置.关键字;
        foreach (连接词; 配置.连接词)
            登记名(连接词);
        foreach (符号, _; 配置.符号关键字)
        {
            if (符号.length > 符号最大长)
                符号最大长 = 符号.length;
        }
        foreach (名; 内置函数表)
            登记名(名);
        foreach (名, _; 内置常量)
            登记名(名);
        foreach (名, _; 配置.标准名别名)
            登记名(名);
    }

    /// 登记一个已声明的名称，使后续切分能够整体识别它。
    void 登记名(string 名)
    {
        if (名 in 关键字)
            return;
        名词[名] = true;
    }

    /// 判断一个词是否属于当前语言的篇章连接词。
    bool 是连接词(string 文)
    {
        return 配置.是连接词(文);
    }

    /// 复位到某个词的起点。只用于同一行内的重读。
    void 复位(size_t 位, int 行, int 列)
    {
        this.位 = 位;
        this.行 = 行;
        this.列 = 列;
    }

    /// 保存扫描位置，供原位探测后恢复。
    struct 词法位置
    {
        size_t 位;
        int 行;
        int 列;
        bool 行首;
    }

    词法位置 保存位置() const
    {
        词法位置 位置;
        位置.位 = 位;
        位置.行 = 行;
        位置.列 = 列;
        位置.行首 = 行首;
        return 位置;
    }

    void 恢复位置(词法位置 位置)
    {
        位 = 位置.位;
        行 = 位置.行;
        列 = 位置.列;
        行首 = 位置.行首;
    }

    /// 从逗号字符处探测后续是否是以完整名称开头的说明状态句。
    /// 新声明名称可能以关键字用字开头，尚未登记，因此这里按源码读取名称。
    bool 逗号后是说明状态句()
    {
        if (位 >= 源.length || 源[位] != '，')
            return false;
        前移();
        while (位 < 源.length)
        {
            if (是行内空白(源[位]))
            {
                前移();
                continue;
            }
            if (源[位] == '\r' || 源[位] == '\n')
            {
                跳过换行();
                行首 = true;
                处理行首();
                if (位 >= 源.length)
                    return false;
                continue;
            }
            if (行首)
            {
                处理行首();
                if (位 >= 源.length)
                    return false;
                continue;
            }
            break;
        }
        try
        {
            auto 名称 = 读取名称(["（", "为", "变为"], false, false);
            if (名称.length == 0)
                return false;
            if (有括号类型标注())
                读取括号类型标注();
            auto 次词 = 取词();
            return 次词.类 == 词类.关键字 &&
                (次词.键 == "为" || 次词.键 == "变为");
        }
        catch (Exception)
        {
            return false;
        }
    }

    private void 前移()
    {
        if (位 >= 源.length)
            return;
        if (源[位] == '\n')
        {
            行++;
            列 = 1;
        }
        else
        {
            列++;
        }
        位++;
    }

    private void 前进(size_t 步数)
    {
        foreach (_; 0 .. 步数)
            前移();
    }

    private void 跳过换行()
    {
        if (位 < 源.length && 源[位] == '\r')
            前移();
        if (位 < 源.length && 源[位] == '\n')
            前移();
    }

    private void 跳过行内空白()
    {
        while (位 < 源.length && 是行内空白(源[位]))
            前移();
    }

    /// 类型标注前的空白不参与语法，换行也可以出现在名称与左圆括号之间。
    private void 跳过类型前空白()
    {
        while (位 < 源.length)
        {
            if (是行内空白(源[位]) || 源[位] == '\r' || 源[位] == '\n')
                前移();
            else
                break;
        }
    }

    private void 跳过圆括号附注()
    {
        if (位 >= 源.length || 源[位] != 配置.左类型括号)
            return;
        int 层数 = 1;
        前移();
        while (位 < 源.length)
        {
            dchar c = 源[位];
            if (c == '\r' || c == '\n')
                词法错误(行, 列, "圆括号附注不能跨行。");
            if (c == 配置.左类型括号)
            {
                层数++;
                前移();
                continue;
            }
            if (c == 配置.右类型括号)
            {
                层数--;
                前移();
                if (层数 == 0)
                    return;
                continue;
            }
            前移();
        }
        词法错误(行, 列, "圆括号附注缺少右半括号。");
    }

    /// 处理行首空白。空白不参与语法，空行与圆括号附注直接跳过。
    private void 处理行首()
    {
        for (;;)
        {
            while (位 < 源.length && 是行内空白(源[位]))
                前移();

            if (位 >= 源.length)
                return;

            if (源[位] == '\r' || 源[位] == '\n')
            {
                跳过换行();
                continue;
            }

            if (源[位] == 配置.左类型括号 && !配置.括号进入词法)
            {
                跳过圆括号附注();
                if (位 >= 源.length)
                    return;
                while (位 < 源.length && 是行内空白(源[位]))
                    前移();
                if (位 >= 源.length)
                    return;
                if (源[位] == '\r' || 源[位] == '\n')
                {
                    跳过换行();
                    continue;
                }
            }

            行首 = false;
            return;
        }
    }

    /// 取出下一个词法单位。
    词 取词()
    {
        for (;;)
        {
            if (位 >= 源.length)
                return 结束词();

            if (行首)
            {
                处理行首();
                if (位 >= 源.length)
                    return 结束词();
            }

            while (位 < 源.length && 是行内空白(源[位]))
                前移();

            if (位 >= 源.length)
                continue;

            dchar c = 源[位];
            if (c == '\r' || c == '\n')
            {
                跳过换行();
                行首 = true;
                continue;
            }
            if (c == 配置.左类型括号 && !配置.括号进入词法)
            {
                跳过圆括号附注();
                continue;
            }
            if (c == 配置.右类型括号 && !配置.括号进入词法)
                词法错误(行, 列, "出现了多余的右圆括号。");
            break;
        }

        size_t 起位 = 位;
        int 起行 = 行;
        int 起列 = 列;
        dchar c = 源[位];

        if (c == 配置.左双引号 || c == 配置.左单引号)
            return 读文(起位, 起行, 起列);
        if (配置.中文数字 && c == '负' && 位 + 1 < 源.length && 是数字汉字(源[位 + 1]))
        {
            // 已登记的完整名称与负数字面量长度相同时，名称优先；
            // 未登记的“负七”“负二”以一元负号加正数字面量解析。
            if (最长登记名长(位) >= 1 + 数字串长(位 + 1))
                return 读名称词(起位, 起行, 起列);
            前移();
            词 w;
            w.类 = 词类.关键字;
            w.文 = "负";
            w.键 = "负";
            w.行 = 起行;
            w.列 = 起列;
            w.起 = 起位;
            return w;
        }
        if (配置.中文数字 && 是数字汉字(c))
        {
            if (最长登记名长(位) >= 数字串长(位))
                return 读名称词(起位, 起行, 起列);
            return 读中文数(起位, 起行, 起列);
        }
        if (c >= '0' && c <= '9')
            return 读阿拉伯数(起位, 起行, 起列);
        if (配置.是名称字符(c))
            return 读名称词(起位, 起行, 起列);
        if (c == '…')
            词法错误(起行, 起列, "省略号“……”只用于字符串，不参与语法。");
        if (c == '—')
            词法错误(起行, 起列, "连接号“—”只用于字符串；表示范围请写“到”。");
        auto 符号词 = 读符号词(起位, 起行, 起列);
        if (符号词.类 == 词类.关键字)
            return 符号词;
        auto 规范 = c in 配置.标点;
        if (规范 !is null)
        {
            前移();
            词 w;
            w.类 = 词类.标点;
            w.文 = *规范;
            w.行 = 起行;
            w.列 = 起列;
            w.起 = 起位;
            return w;
        }
        if (c < 128)
            词法错误(起行, 起列, format("无法识别的字符“%s”。请使用当前语言支持的标点。", to!string(c)));
        词法错误(起行, 起列, format("无法识别的字符“%s”。", to!string(c)));
        return 词.init;
    }

    private 词 结束词()
    {
        词 w;
        w.类 = 词类.结束;
        w.行 = 行;
        w.列 = 列;
        w.起 = 位;
        return w;
    }

    /// 读取语言配置登记的符号关键字，例如英文的“>=”和“+”。
    private 词 读符号词(size_t 起位, int 起行, int 起列)
    {
        if (符号最大长 == 0)
            return 词.init;
        size_t 可读 = 源.length - 位;
        size_t 最大 = 符号最大长 < 可读 ? 符号最大长 : 可读;
        for (size_t len = 最大; len > 0; --len)
        {
            auto s = to!string(源[位 .. 位 + len]);
            if (s !in 配置.符号关键字)
                continue;
            前进(len);
            词 w;
            w.类 = 词类.关键字;
            w.文 = s;
            w.键 = 配置.符号关键字[s];
            w.行 = 起行;
            w.列 = 起列;
            w.起 = 起位;
            return w;
        }
        return 词.init;
    }

    private 词 读文(size_t 起位, int 起行, int 起列)
    {
        dchar 开 = 源[位];
        dchar 闭 = 开 == 配置.左双引号 ? 配置.右双引号 : 配置.右单引号;
        前移();
        auto 缓冲 = appender!string;
        while (位 < 源.length)
        {
            dchar c = 源[位];
            if (c == 闭)
            {
                前移();
                词 w;
                w.类 = 词类.文;
                w.文 = 缓冲.data;
                w.行 = 起行;
                w.列 = 起列;
                w.起 = 起位;
                return w;
            }
            if (c == '\r' || c == '\n')
                词法错误(起行, 起列, "字符串缺少右引号。");
            if (c == '\\')
            {
                前移();
                if (位 >= 源.length)
                    词法错误(起行, 起列, "字符串缺少右引号。");
                dchar e = 源[位];
                前移();
                switch (e)
                {
                    case 'n': 缓冲.put("\n"); break;
                    case 't': 缓冲.put("\t"); break;
                    case '\\': 缓冲.put("\\"); break;
                    case '”': 缓冲.put("”"); break;
                    case '“': 缓冲.put("“"); break;
                    case '’': 缓冲.put("’"); break;
                    case '‘': 缓冲.put("‘"); break;
                    default: 缓冲.put(to!string(e)); break;
                }
                continue;
            }
            缓冲.put(to!string(c));
            前移();
        }
        词法错误(起行, 起列, "字符串缺少右引号。");
        return 词.init;
    }

    private 词 读中文数(size_t 起位, int 起行, int 起列)
    {
        bool 负 = false;
        if (源[位] == '负')
        {
            负 = true;
            前移();
        }
        size_t 数起 = 位;
        while (位 < 源.length)
        {
            dchar c = 源[位];
            if (是数字汉字(c))
            {
                前移();
                continue;
            }
            if (c == '点' && 位 + 1 < 源.length && 是数字汉字(源[位 + 1]))
            {
                前移();
                continue;
            }
            break;
        }
        auto 文本 = to!string(源[数起 .. 位]);
        bool 含点 = false;
        foreach (dchar 字; 文本)
            if (字 == '点')
                含点 = true;
        double 值;
        try
            值 = 解析中文数(文本);
        catch (Exception)
            词法错误(起行, 起列, "无法解析中文数字“" ~ 文本 ~ "”。");
        if (负)
            值 = -值;
        词 w;
        w.类 = 词类.数;
        w.值 = 值;
        if (!负 && !含点)
        {
            try
            {
                w.整数值 = 解析中文整数(文本.to!(dstring));
                w.有整数值 = true;
            }
            catch (Exception)
                词法错误(起行, 起列, "整数常量“" ~ 文本 ~ "”超出六十四位范围。");
        }
        w.文 = 文本;
        w.行 = 起行;
        w.列 = 起列;
        w.起 = 起位;
        return w;
    }

    private 词 读阿拉伯数(size_t 起位, int 起行, int 起列)
    {
        size_t 起 = 位;
        bool 见点 = false;
        bool 十六进制 = false;
        if (源[位] == '0' && 位 + 1 < 源.length &&
            (源[位 + 1] == 'x' || 源[位 + 1] == 'X'))
        {
            十六进制 = true;
            前移();
            前移();
            size_t 数字起 = 位;
            while (位 < 源.length && 是十六进制数字(源[位]))
                前移();
            if (位 == 数字起)
                词法错误(起行, 起列, "十六进制常量应在“0x”之后写数字。");
        }
        else
        {
            while (位 < 源.length)
            {
                dchar c = 源[位];
                if (c >= '0' && c <= '9')
                {
                    前移();
                    continue;
                }
                if (c == '.' && !见点 && 位 + 1 < 源.length &&
                    源[位 + 1] >= '0' && 源[位 + 1] <= '9')
                {
                    见点 = true;
                    前移();
                    continue;
                }
                break;
            }
        }
        auto 文本 = to!string(源[起 .. 位]);
        词 w;
        w.类 = 词类.数;
        if (十六进制)
        {
            try
            {
                w.整数值 = to!ulong(文本[2 .. $], 16);
                w.有整数值 = true;
                w.值 = cast(double)w.整数值;
            }
            catch (Exception)
                词法错误(起行, 起列, "十六进制常量“" ~ 文本 ~ "”超出六十四位范围。");
        }
        else if (!见点)
        {
            try
            {
                w.整数值 = to!ulong(文本);
                w.有整数值 = true;
                w.值 = cast(double)w.整数值;
            }
            catch (Exception)
                词法错误(起行, 起列, "整数常量“" ~ 文本 ~ "”超出六十四位范围。");
        }
        else
        {
            try
                w.值 = 文本.to!double;
            catch (Exception)
                词法错误(起行, 起列, "无法解析数字“" ~ 文本 ~ "”。");
        }
        w.文 = 文本;
        w.行 = 起行;
        w.列 = 起列;
        w.起 = 起位;
        return w;
    }

    private static bool 是十六进制数字(dchar c)
    {
        return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') ||
            (c >= 'A' && c <= 'F');
    }

    private 词 读名称词(size_t 起位, int 起行, int 起列)
    {
        if (配置.拉丁名称 && 是拉丁名称字符(源[位]))
            return 读拉丁词(起位, 起行, 起列);

        size_t 末 = 位;
        while (末 < 源.length && 配置.是名称字符(源[末]))
            末++;
        size_t 最大 = 末 - 位;

        for (size_t len = 最大; len > 0; --len)
        {
            auto s = to!string(源[位 .. 位 + len]);
            if (s in 名词)
            {
                前进(len);
                词 w;
                w.类 = 词类.标识;
                w.文 = s;
                w.键 = s;
                w.行 = 起行;
                w.列 = 起列;
                w.起 = 起位;
                return w;
            }
            if (s in 关键字)
            {
                前进(len);
                词 w;
                w.类 = 词类.关键字;
                w.文 = s;
                w.键 = 关键字[s];
                w.行 = 起行;
                w.列 = 起列;
                w.起 = 起位;
                return w;
            }
        }

        size_t p = 位 + 1;
        while (p < 末 && !有词开始于(p))
            p++;
        auto s = to!string(源[位 .. p]);
        前进(p - 位);
        词 w;
        w.类 = 词类.标识;
        w.文 = s;
        w.键 = s;
        w.行 = 起行;
        w.列 = 起列;
        w.起 = 起位;
        return w;
    }

    /// 拉丁语言按完整单词匹配关键字，避免把“setter”切成“set”和“ter”。
    private 词 读拉丁词(size_t 起位, int 起行, int 起列)
    {
        size_t 末 = 位;
        while (末 < 源.length && 是拉丁名称字符(源[末]))
            末++;
        auto s = to!string(源[位 .. 末]);
        前进(末 - 位);
        词 w;
        w.类 = 词类.标识;
        w.文 = s;
        w.键 = s;
        if (s in 关键字)
        {
            w.类 = 词类.关键字;
            w.键 = 关键字[s];
        }
        w.行 = 起行;
        w.列 = 起列;
        w.起 = 起位;
        return w;
    }

    private bool 试匹配(size_t 起, string 文)
    {
        auto 字 = 文.to!(dstring);
        if (起 + 字.length > 源.length)
            return false;
        foreach (i, dchar c; 字)
        {
            if (源[起 + i] != c)
                return false;
        }
        return true;
    }

    private bool 有词开始于(size_t 起)
    {
        return 最长词长(起) > 0;
    }

    /// 返回从指定位置起最长的已登记名称长度，不看关键字。
    /// 中文数字开头的名称比数字串更长时，应优先按完整名称识别。
    private size_t 最长登记名长(size_t 起)
    {
        size_t 末 = 起;
        while (末 < 源.length && 配置.是名称字符(源[末]))
            末++;
        size_t 最大 = 末 - 起;
        for (size_t len = 最大; len > 0; --len)
        {
            auto s = to!string(源[起 .. 起 + len]);
            if (s in 名词)
                return len;
        }
        return 0;
    }

    /// 返回从指定位置起最长的已登记名称或关键字长度，没有则返回零。
    private size_t 最长词长(size_t 起)
    {
        size_t 末 = 起;
        while (末 < 源.length && 配置.是名称字符(源[末]))
            末++;
        size_t 最大 = 末 - 起;
        for (size_t len = 最大; len > 0; --len)
        {
            auto s = to!string(源[起 .. 起 + len]);
            if (s in 名词 || s in 关键字)
                return len;
        }
        return 0;
    }

    /// 返回从指定位置起的连续中文数字串长度。
    private size_t 数字串长(size_t 起)
    {
        size_t p = 起;
        while (p < 源.length)
        {
            dchar c = 源[p];
            if (是数字汉字(c))
            {
                p++;
                continue;
            }
            if (c == '点' && p + 1 < 源.length && 是数字汉字(源[p + 1]))
            {
                p++;
                continue;
            }
            break;
        }
        return p - 起;
    }

    /// 判断从指定位置起是否出现语法层给出的规范终止符。
    /// 解析器使用规范标点与规范键，词法层负责匹配当前语言的实际写法。
    private bool 终止匹配(size_t 起, string 终止)
    {
        bool 已匹配;
        if (试匹配(起, 终止))
            已匹配 = true;
        else
        {
            foreach (写法, 键; 配置.关键字)
            {
                if (键 == 终止 && 试匹配(起, 写法))
                {
                    已匹配 = true;
                    break;
                }
            }
            if (!已匹配)
            {
                foreach (写法, 规范; 配置.标点)
                {
                    if (规范 == 终止 && 试匹配(起, to!string(写法)))
                    {
                        已匹配 = true;
                        break;
                    }
                }
            }
        }
        if (!已匹配)
            return false;
        // “函数”作为定义关键字时只认末尾的“函数接受/返回/如下”，
        // 让“进入函数”“离开函数”这类名称可以完整读取。
        if (终止 == "函数")
        {
            size_t 后 = 起 + 2;
            return 试匹配(后, "接受") || 试匹配(后, "返回") ||
                试匹配(后, "如下") || 试匹配(后, "可能失败");
        }
        return true;
    }

    /// 读取一个名称，直到遇到终止关键字、标点或指定的数字边界。
    /// 调用前应保证词法缓冲区为空，否则先回退。
    string 读取名称(string[] 终止, bool 止于数字 = false, bool 允许关键字 = false)
    {
        跳过行内空白();
        size_t 起 = 位;
        int 起行 = 行;
        int 起列 = 列;
        size_t 保护结束 = 起;
        auto 登记长 = 最长登记名长(起);
        if (登记长 > 0)
            保护结束 = 起 + 登记长;
        if (配置.拉丁名称 && 位 < 源.length && 是拉丁名称字符(源[位]))
        {
            while (位 < 源.length && 是拉丁名称字符(源[位]))
                前移();
            auto 名 = to!string(源[起 .. 位]);
            校验名称(名, 起行, 起列, 允许关键字);
            return 名;
        }
        while (位 < 源.length && 配置.是名称字符(源[位]))
        {
            if (位 > 起)
            {
                bool 停 = false;
                if (位 >= 保护结束)
                {
                    foreach (t; 终止)
                    {
                        if (终止匹配(位, t))
                        {
                            停 = true;
                            break;
                        }
                    }
                }
                if (停)
                    break;
                if (位 >= 保护结束 && 止于数字 && 配置.中文数字 &&
                    (是数字汉字(源[位]) || 源[位] == '负'))
                    break;
            }
            前移();
        }
        if (位 == 起)
            词法错误(起行, 起列, "此处应为一个名称。");
        auto 名 = to!string(源[起 .. 位]);
        校验名称(名, 起行, 起列, 允许关键字);
        return 名;
    }

    /// 判断名称之后是否紧跟括号类型标注。空白与换行不影响判断。
    bool 有括号类型标注()
    {
        跳过类型前空白();
        return 位 < 源.length && 源[位] == 配置.左类型括号;
    }

    /// 读取“（类型）”形式的类型标注。类型名由语言配置固定。
    string 读取括号类型标注()
    {
        跳过类型前空白();
        int 起行 = 行;
        int 起列 = 列;
        if (位 >= 源.length || 源[位] != 配置.左类型括号)
            词法错误(起行, 起列, format("类型标注应以“%s”开始。", to!string(配置.左类型括号)));
        前移();
        跳过行内空白();
        if (位 < 源.length && (源[位] == '\r' || 源[位] == '\n'))
            词法错误(起行, 起列, "类型标注不能跨行。");
        if (位 >= 源.length || 源[位] == 配置.右类型括号)
            词法错误(起行, 起列, "类型标注不能为空。");
        string 类型 = 读取类型表达式();
        跳过行内空白();
        if (位 < 源.length && (源[位] == '\r' || 源[位] == '\n'))
            词法错误(起行, 起列, "类型标注不能跨行。");
        if (位 >= 源.length || 源[位] != 配置.右类型括号)
            词法错误(起行, 起列, format("类型标注缺少右半“%s”。", to!string(配置.右类型括号)));
        前移();
        return 类型;
    }

    /// 读取一个类型表达式。表类型可以在括号中写元素类型，例如“表（数值）”。
    string 读取类型表达式()
    {
        跳过行内空白();
        auto 类型 = 读取类型名();
        跳过行内空白();
        if (位 >= 源.length || 源[位] != 配置.左类型括号)
            return 类型;
        if (类型 != 表类型)
            词法错误(行, 列, "只有表类型可以写元素类型。");
        前移();
        跳过行内空白();
        if (位 < 源.length && (源[位] == '\r' || 源[位] == '\n'))
            词法错误(行, 列, "表元素类型不能跨行。");
        if (位 >= 源.length || 源[位] == 配置.右类型括号)
            词法错误(行, 列, "表元素类型不能为空。");
        auto 元素 = 读取类型表达式();
        跳过行内空白();
        if (位 >= 源.length || 源[位] != 配置.右类型括号)
            词法错误(行, 列, format("表元素类型缺少右半“%s”。", to!string(配置.右类型括号)));
        前移();
        return 带元素表类型(元素);
    }

    /// 读取类型名，并映射为语言无关的规范类型名。
    /// 记录类型名由源码定义，可以用“·”连接模块命名空间；
    /// 扫描阶段只剔除空名称，具体存在性由类型检查确认。
    string 读取类型名()
    {
        跳过行内空白();
        int 起行 = 行;
        int 起列 = 列;
        auto 类型 = 读取类型段();
        if (类型.length == 0)
            词法错误(起行, 起列, "此处应写类型名。");
        for (;;)
        {
            跳过行内空白();
            if (位 >= 源.length || 源[位] != '·')
                break;
            int 点行 = 行;
            int 点列 = 列;
            前移();
            跳过行内空白();
            auto 段 = 读取类型段();
            if (段.length == 0)
                词法错误(点行, 点列, "“·”之后应写类型名。");
            类型 ~= "·" ~ 段;
        }
        return 类型;
    }

    /// 读取类型名的一段，并应用语言的类型别名。
    private string 读取类型段()
    {
        跳过行内空白();
        size_t 起 = 位;
        if (配置.拉丁名称 && 位 < 源.length && 是拉丁名称字符(源[位]))
        {
            while (位 < 源.length && 是拉丁名称字符(源[位]))
                前移();
            auto 文本 = to!string(源[起 .. 位]);
            if (文本 in 配置.类型别名)
                return 规范类型名(配置.类型别名[文本]);
            return 规范类型名(文本);
        }
        while (位 < 源.length && (配置.是名称字符(源[位]) || 是拉丁名称字符(源[位])))
            前移();
        auto 文本 = to!string(源[起 .. 位]);
        if (文本 in 配置.类型别名)
            return 规范类型名(配置.类型别名[文本]);
        return 规范类型名(文本);
    }

    void 校验名称(string 名, int 行, int 列, bool 允许关键字 = false)
    {
        if (!允许关键字)
        {
            if (名 in 关键字)
                词法错误(行, 列, "名称“" ~ 名 ~ "”与关键字冲突。");
            // 单字符名称不会与更长的关键字匹配，因此只检查多字符名称的前缀歧义。
            if (配置.关键字开头检查 && 名.to!(dstring).length > 1)
            {
                foreach (k, _; 关键字)
                {
                    if (k.length > 名.length && k[0 .. 名.length] == 名)
                        词法错误(行, 列, "名称“" ~ 名 ~ "”是关键字“" ~ k ~ "”的开头，容易混淆。");
                }
                foreach (写法, 键; 关键字)
                {
                    if (键 == "的" && 名.canFind(写法))
                        词法错误(行, 列, "名称不得包含“" ~ 写法 ~ "”。");
                }
            }
        }
        if (名.length == 0)
            词法错误(行, 列, "名称不能为空。");
        if (配置.中文数字 && 是数字汉字(名.to!(dstring)[0]))
        {
            // 纯数字串仍保留为数字字面量；带后续名称用字的名称可以登记，
            // 由词法按完整名称优先识别，例如“零址”。
            bool 纯数字 = true;
            foreach (dchar c; 名.to!(dstring))
            {
                if (!是数字汉字(c) && c != '点')
                {
                    纯数字 = false;
                    break;
                }
            }
            if (纯数字)
                词法错误(行, 列, "名称不得只由数字用字组成。");
        }
        if (名[0] >= '0' && 名[0] <= '9')
            词法错误(行, 列, "名称不得以数字开头。");
    }

    /// 读取书名号中的模块名。
    string 读取书名()
    {
        跳过行内空白();
        if (位 >= 源.length || 源[位] != 配置.左书名号)
            词法错误(行, 列, "导入关键字之后应写模块名的左书名号。");
        前移();
        return 读取书名内容();
    }

    /// 读取已经越过左书名号之后的模块名内容，并消费右书名号。
    string 读取书名内容()
    {
        跳过行内空白();
        size_t 起 = 位;
        while (位 < 源.length && 源[位] != 配置.右书名号)
        {
            if (源[位] == '\r' || 源[位] == '\n')
                词法错误(行, 列, "书名号缺少右半。");
            前移();
        }
        if (位 >= 源.length)
            词法错误(行, 列, "书名号缺少右半。");
        auto 名 = to!string(源[起 .. 位]);
        前移();
        return 名;
    }
}
