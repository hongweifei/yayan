module 前端.语法.词流;

import 公共.诊断 : 语法错误;
import 前端.词法.词法单元 : 词, 词类;
import 前端.语言.配置 : 语法风格;

/// 语法分析的词流读取与语句边界判断。
mixin template 词流状态()
{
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

    /// 回退到某个词的起点，用于顶层在读取名称后判断句式。
    protected void 复位到(词 w)
    {
        缓冲.length = 0;
        词法.复位(w.起, w.行, w.列);
    }

    /// 把词法器对齐到预读缓冲的起点。直接调用词法器读取之前必须先对齐，
    /// 否则词法器已经越过预读词，读到的内容与语法位置不一致。
    protected void 对齐词法()
    {
        if (缓冲.length == 0)
            return;
        auto w = 缓冲[0];
        缓冲.length = 0;
        词法.复位(w.起, w.行, w.列);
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
            语法错误(看().行, 看().列, 消息);
        取();
    }

    protected void 期待标(string 文, string 消息)
    {
        if (!遇标(文))
            语法错误(看().行, 看().列, 消息);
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
        if (是语句分隔逗号())
        {
            auto w = 取();
            上一结束符 = w.文;
            return w;
        }
        语法错误(看().行, 看().列, "语句应以“。”“？”“！”或“；”结束。");
        return 词.init;
    }

    /// 判断当前逗号是否分隔同组语句：逗号之后开始一条新语句。
    /// 并列成分之间只用顿号，逗号只承担语句分隔。
    protected bool 是语句分隔逗号(bool 输出后 = false)
    {
        if (!遇标("，"))
            return false;
        auto 首 = 看(1);
        if (是语句开头(首) || 是说明状态起句(首, 看(2)) ||
            是连接词起句(首, 看(2)) ||
            首.文 == "并且" || 首.文 == "而且")
            return true;
        if (语言.语法 == 语法风格.中文)
        {
            if (输出后)
            {
                if (输出后是明确新语句())
                    return true;
            }
            else if (是中文自然语句开头(首))
                return true;
        }
        return 逗号后是说明状态();
    }

    /// 中文逗号可以分隔自然语句。标识、数字、字符串以及能开启表达式或
    /// 声明的关键字都可以成为下一句开头。
    private bool 是中文自然语句开头(词 w)
    {
        if (语言.语法 != 语法风格.中文)
            return false;
        if (w.类 == 词类.标识 || w.类 == 词类.数 || w.类 == 词类.文)
            return true;
        if (w.类 != 词类.关键字)
            return false;
        switch (w.键)
        {
            case "以":
            case "求":
            case "表":
            case "记录":
            case "映射":
            case "枚举":
            case "真":
            case "假":
            case "空":
            case "负":
            case "引":
            case "尝试执行":
            case "尝试":
            case "如果出错":
            case "报错":
            case "将":
            case "离开时":
                return true;
            default:
                return false;
        }
    }

    /// 输出语句之后的逗号只有在后面明确开始新语句时才作语句分隔，
    /// 避免把“输出甲，乙”误当成两条语句而吞掉实参。
    private bool 输出后是明确新语句()
    {
        auto 首 = 看(1);
        if (首.类 == 词类.标识)
        {
            if (是已知函数(首.文))
                return true;
            for (int k = 2; k < 10; ++k)
            {
                auto w = 看(k);
                if (w.类 == 词类.结束)
                    break;
                if (w.类 == 词类.标点)
                {
                    if (w.文 == "。" || w.文 == "？" || w.文 == "！" ||
                        w.文 == "；" || w.文 == "，" || w.文 == "：")
                        break;
                    continue;
                }
                if (w.类 == 词类.关键字 &&
                    (w.键 == "变为" || w.键 == "固定" || w.键 == "为" ||
                     w.键 == "增加" || w.键 == "追加" ||
                     w.键 == "加上" || w.键 == "末尾"))
                    return true;
            }
            return false;
        }
        if (首.类 != 词类.关键字)
            return false;
        return 首.键 == "以" || 首.键 == "求" ||
            首.键 == "表" || 首.键 == "引" ||
            首.键 == "尝试执行" || 首.键 == "尝试" ||
            首.键 == "如果出错" || 首.键 == "报错" || 首.键 == "将" || 首.键 == "离开时";
    }

    /// 以名称开头、且名称含关键字用字时，词流会按已登记名称切分，未登记的
    /// 新声明名不会被“是说明状态起句”直接识别；这里回到逗号后按完整名称原文探测。
    private bool 逗号后是说明状态()
    {
        auto 保存缓冲 = 缓冲.dup;
        auto 保存位置 = 词法.保存位置();
        scope (exit)
        {
            缓冲 = 保存缓冲;
            词法.恢复位置(保存位置);
        }
        复位到(看());
        try
            return 词法.逗号后是说明状态句();
        catch (编译错误)
        {
            return false;
        }
    }

    /// 判断一个词能否作为逗号之后的语句开头。“设”与“令”是英文 let、set 的规范键。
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
            case "对于":
            case "返回":
            case "跳出":
            case "继续":
            case "尝试执行":
            case "尝试":
            case "如果出错":
            case "报错":
            case "将":
            case "离开时":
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

    /// 判断逗号之后是否开始一条说明状态句。类型标注已经由词法层跳过，
    /// 因此“甲（数值）为三”与“甲为三”都表现为名称后接“为”。
    protected bool 是说明状态起句(词 首, 词 次)
    {
        return 首.类 == 词类.标识 && 次.类 == 词类.关键字 &&
            (次.键 == "为" || 次.键 == "变为");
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

    /// 判断名称之后是否紧跟“（类型）”形式的类型标注。
    protected bool 有括号类型标注()
    {
        对齐词法();
        return 词法.有括号类型标注();
    }

    /// 读取“（类型）”形式的类型标注。调用前应确认名称之后紧跟左圆括号。
    protected string 读括号类型标注()
    {
        对齐词法();
        return 词法.读取括号类型标注();
    }

    /// 读取名称。若当前已有预读词，先回退到它的起点。
    protected string 取名称(string[] 终止, bool 止于数字 = false, bool 允许关键字 = false)
    {
        对齐词法();
        return 词法.读取名称(终止, 止于数字, 允许关键字);
    }
}
