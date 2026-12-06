module 前端.词法.扫描器;

import std.algorithm.searching : canFind;
import std.array : appender;
import std.conv : to;
import std.format : format;

import 基础.诊断;
import 前端.中文数字;
import 前端.词法.词法单元;
import 前端.词法.关键字;
import 前端.词法.连接词;
import 前端.词法.标点;
import 语言.内置;
import 语言.类型;

private bool 是汉(dchar c)
{
    return (c >= 0x3400 && c <= 0x4DBF) ||
           (c >= 0x4E00 && c <= 0x9FFF) ||
           (c >= 0xF900 && c <= 0xFAFF);
}

private bool 是行内空白(dchar c)
{
    return c == ' ' || c == '\t' || c == '\u3000';
}

/// 中文词法分析器。以标点、关键字和已登记名称为切分依据，不依赖空格。
class 词法器
{
    dstring 源;
    size_t 位;
    int 行 = 1;
    int 列 = 1;
    bool[string] 名词;
    string[string] 关键字;

    private bool 行首 = true;

    this(string 文本)
    {
        this.源 = 文本.to!(dstring);
        if (this.源.length > 0 && this.源[0] == '\uFEFF')
            this.源 = this.源[1 .. $];
        this.关键字 = 建关键字表();
        foreach (连接词; 连接词表)
            登记名(连接词);
        foreach (名; 内置函数表)
            登记名(名);
        foreach (名, _; 内置常量)
            登记名(名);
    }

    /// 登记一个已声明的名称，使后续切分能够整体识别它。
    void 登记名(string 名)
    {
        名词[名] = true;
    }

    /// 复位到某个词的起点。只用于同一行内的重读。
    void 复位(size_t 位, int 行, int 列)
    {
        this.位 = 位;
        this.行 = 行;
        this.列 = 列;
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
        if (位 >= 源.length || 源[位] != '（')
            return;
        int 层数 = 1;
        前移();
        while (位 < 源.length)
        {
            dchar c = 源[位];
            if (c == '\r' || c == '\n')
                抛错(行, 列, "圆括号附注不能跨行。");
            if (c == '（')
            {
                层数++;
                前移();
                continue;
            }
            if (c == '）')
            {
                层数--;
                前移();
                if (层数 == 0)
                    return;
                continue;
            }
            前移();
        }
        抛错(行, 列, "圆括号附注缺少右半“）”。");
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

            if (源[位] == '（')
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
            if (c == '（')
            {
                跳过圆括号附注();
                continue;
            }
            if (c == '）')
                抛错(行, 列, "出现了多余的右圆括号“）”。");
            break;
        }

        size_t 起位 = 位;
        int 起行 = 行;
        int 起列 = 列;
        dchar c = 源[位];

        if (c == '“' || c == '‘')
            return 读文(起位, 起行, 起列);
        if (c == '负' && 位 + 1 < 源.length && 是数字汉字(源[位 + 1]))
            return 读中文数(起位, 起行, 起列);
        if (是数字汉字(c))
        {
            if (最长词长(位) > 数字串长(位))
                return 读汉词(起位, 起行, 起列);
            return 读中文数(起位, 起行, 起列);
        }
        if (c >= '0' && c <= '9')
            return 读阿拉伯数(起位, 起行, 起列);
        if (是汉(c))
            return 读汉词(起位, 起行, 起列);
        if (c == '…')
            抛错(起行, 起列, "省略号“……”只用于字符串，不参与语法。");
        if (c == '—')
            抛错(起行, 起列, "连接号“—”只用于字符串；表示范围请写“到”。");
        if (是标点(c))
        {
            前移();
            词 w;
            w.类 = 词类.标点;
            w.文 = to!string(c);
            w.行 = 起行;
            w.列 = 起列;
            w.起 = 起位;
            return w;
        }
        if (c < 128)
            抛错(起行, 起列, format("无法识别的字符“%s”。代码中的标点应使用中文全角形式。", to!string(c)));
        抛错(起行, 起列, format("无法识别的字符“%s”。", to!string(c)));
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

    private 词 读文(size_t 起位, int 起行, int 起列)
    {
        dchar 开 = 源[位];
        dchar 闭 = 开 == '“' ? '”' : '’';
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
                抛错(起行, 起列, "字符串缺少右引号。");
            if (c == '\\')
            {
                前移();
                if (位 >= 源.length)
                    抛错(起行, 起列, "字符串缺少右引号。");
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
        抛错(起行, 起列, "字符串缺少右引号。");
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
        double 值;
        try
            值 = 解析中文数(文本);
        catch (Exception)
            抛错(起行, 起列, "无法解析中文数字“" ~ 文本 ~ "”。");
        if (负)
            值 = -值;
        词 w;
        w.类 = 词类.数;
        w.值 = 值;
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
        while (位 < 源.length)
        {
            dchar c = 源[位];
            if (c >= '0' && c <= '9')
            {
                前移();
                continue;
            }
            if (c == '.' && !见点)
            {
                见点 = true;
                前移();
                continue;
            }
            break;
        }
        auto 文本 = to!string(源[起 .. 位]);
        词 w;
        w.类 = 词类.数;
        try
            w.值 = 文本.to!double;
        catch (Exception)
            抛错(起行, 起列, "无法解析数字“" ~ 文本 ~ "”。");
        w.文 = 文本;
        w.行 = 起行;
        w.列 = 起列;
        w.起 = 起位;
        return w;
    }

    private 词 读汉词(size_t 起位, int 起行, int 起列)
    {
        size_t 末 = 位;
        while (末 < 源.length && 是汉(源[末]))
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

    /// 返回从指定位置起最长的已登记名称或关键字长度，没有则返回零。
    private size_t 最长词长(size_t 起)
    {
        size_t 末 = 起;
        while (末 < 源.length && 是汉(源[末]))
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

    /// 读取一个名称，直到遇到终止关键字、标点或指定的数字边界。
    /// 调用前应保证词法缓冲区为空，否则先回退。
    string 读取名称(string[] 终止, bool 止于数字 = false)
    {
        跳过行内空白();
        size_t 起 = 位;
        int 起行 = 行;
        int 起列 = 列;
        while (位 < 源.length && 是汉(源[位]))
        {
            if (位 > 起)
            {
                bool 停 = false;
                foreach (t; 终止)
                {
                    if (试匹配(位, t))
                    {
                        停 = true;
                        break;
                    }
                }
                if (停)
                    break;
                if (止于数字 && (是数字汉字(源[位]) || 源[位] == '负'))
                    break;
            }
            前移();
        }
        if (位 == 起)
            抛错(起行, 起列, "此处应为一个名称。");
        auto 名 = to!string(源[起 .. 位]);
        校验名称(名, 起行, 起列);
        return 名;
    }

    /// 判断名称之后是否紧跟括号类型标注。空白与换行不影响判断。
    bool 有括号类型标注()
    {
        跳过类型前空白();
        return 位 < 源.length && 源[位] == '（';
    }

    /// 读取“（类型）”形式的类型标注。类型名由语言固定，括号内只允许一个类型名。
    string 读取括号类型标注()
    {
        跳过类型前空白();
        int 起行 = 行;
        int 起列 = 列;
        if (位 >= 源.length || 源[位] != '（')
            抛错(起行, 起列, "类型标注应以“（”开始。");
        前移();
        跳过行内空白();
        if (位 < 源.length && (源[位] == '\r' || 源[位] == '\n'))
            抛错(起行, 起列, "类型标注不能跨行。");
        if (位 >= 源.length || 源[位] == '）')
            抛错(起行, 起列, "类型标注不能为空。");
        string 类型 = 读取类型名();
        跳过行内空白();
        if (位 < 源.length && (源[位] == '\r' || 源[位] == '\n'))
            抛错(起行, 起列, "类型标注不能跨行。");
        if (位 >= 源.length || 源[位] != '）')
            抛错(起行, 起列, "类型标注缺少右半“）”。");
        前移();
        return 类型;
    }

    /// 读取类型名。类型名由语言固定，不登记为普通名称，以免切分用户标识符。
    string 读取类型名()
    {
        跳过行内空白();
        size_t 起 = 位;
        int 起行 = 行;
        int 起列 = 列;
        foreach (长度; [2, 1])
        {
            if (起 + 长度 > 源.length)
                continue;
            auto 候选 = to!string(源[起 .. 起 + 长度]);
            if (是类型名(候选))
            {
                auto 后 = 起 + 长度;
                if (后 < 源.length && 是汉(源[后]) && !有词开始于(后))
                    continue;
                前进(长度);
                return 候选;
            }
        }
        size_t 末 = 起;
        while (末 < 源.length && 是汉(源[末]))
        {
            if (末 > 起 && 有词开始于(末))
                break;
            末++;
        }
        auto 文本 = to!string(源[起 .. 末]);
        抛错(起行, 起列, "未知类型“" ~ 文本 ~ "”。");
        return "";
    }

    void 校验名称(string 名, int 行, int 列)
    {
        if (名 in 关键字)
            抛错(行, 列, "名称“" ~ 名 ~ "”与关键字冲突。");
        foreach (k, _; 关键字)
        {
            if (k.length > 名.length && k[0 .. 名.length] == 名)
                抛错(行, 列, "名称“" ~ 名 ~ "”是关键字“" ~ k ~ "”的开头，容易混淆。");
        }
        if (名.canFind('的'))
            抛错(行, 列, "名称不得包含“的”。");
        auto 字 = 名.to!(dstring);
        if (字.length == 0 || 是数字汉字(字[0]))
            抛错(行, 列, "名称不得以数字用字开头。");
    }

    /// 读取书名号中的模块名。
    string 读取书名()
    {
        跳过行内空白();
        if (位 >= 源.length || 源[位] != '《')
            抛错(行, 列, "“引”之后应写书名号中的模块名。");
        前移();
        size_t 起 = 位;
        while (位 < 源.length && 源[位] != '》')
        {
            if (源[位] == '\r' || 源[位] == '\n')
                抛错(行, 列, "书名号缺少右半“》”。");
            前移();
        }
        if (位 >= 源.length)
            抛错(行, 列, "书名号缺少右半“》”。");
        auto 名 = to!string(源[起 .. 位]);
        前移();
        return 名;
    }
}
