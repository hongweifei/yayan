module 基础.诊断目录;

import std.format : format;
import std.regex : matchFirst;
import std.array : replace;

/// 诊断位置前缀。中文保持原有格式，其他语言采用各自的行列写法。
string 诊断位置(string 语言, int 行, int 列)
{
    switch (语言)
    {
        case "中文":
        case "伪中国语":
            return format("第 %d 行第 %d 列：", 行, 列);
        case "英文":
            return format("line %d, column %d: ", 行, 列);
        case "日文":
            return format("%d 行 %d 列：", 行, 列);
        default:
            return format("第 %d 行第 %d 列：", 行, 列);
    }
}

/// 把规范中文诊断说明翻译为源码语言。未登记的消息保留中文原文。
string 诊断说明(string 中文, string 语言)
{
    if (语言 == "中文" || 语言.length == 0)
        return 中文;
    if (语言 == "英文")
        return 英文诊断(中文);
    if (语言 == "日文")
        return 日文诊断(中文);
    if (语言 == "伪中国语")
        return 伪中国诊断(中文);
    return 中文;
}

private string 英文诊断原文(string 说明)
{
    // 静态消息
    switch (说明)
    {
        case "圆括号附注不能跨行。": return "A parenthesized note cannot span lines.";
        case "圆括号附注缺少右半括号。": return "The parenthesized note is missing its closing parenthesis.";
        case "出现了多余的右圆括号。": return "There is an unmatched closing parenthesis.";
        case "省略号“……”只用于字符串，不参与语法。": return "The ellipsis “……” is only allowed inside strings.";
        case "连接号“—”只用于字符串；表示范围请写“到”。": return "The dash “—” is only allowed inside strings; write “to” for a range.";
        case "字符串缺少右引号。": return "The string is missing its closing quote.";
        case "此处应为一个名称。": return "A name is required here.";
        case "类型标注不能跨行。": return "A type annotation cannot span lines.";
        case "类型标注不能为空。": return "A type annotation cannot be empty.";
        case "名称不能为空。": return "A name cannot be empty.";
        case "名称不得以数字用字开头。": return "A name cannot start with a numeral character.";
        case "名称不得以数字开头。": return "A name cannot start with a digit.";
        case "导入关键字之后应写模块名的左书名号。": return "An import must be followed by the opening angle bracket of a module name.";
        case "书名号缺少右半。": return "The module name is missing its closing angle bracket.";
        case "语句应以“。”“？”“！”或“；”结束。": return "A statement must end with “。”, “？”, “！”, or “；”.";
        case "内部错误：缺少作用域。": return "Internal error: no active scope.";
        case "“·”之后应写名称。": return "A name must follow “·”.";
        case "内部错误：读取类型标注前有多余的预读词。": return "Internal error: unexpected lookahead before a type annotation.";
        case "函数定义只能位于顶层。": return "A function definition can only appear at top level.";
        case "“引”只能位于顶层。": return "An import can only appear at top level.";
        case "返回语句只能出现在函数体内。": return "A return statement can only appear inside a function.";
        case "“跳出”只能出现在循环体内。": return "“break” can only appear inside a loop.";
        case "“继续”只能出现在循环体内。": return "“continue” can only appear inside a loop.";
        case "函数体应以“返回”或“：”开始。": return "A function body must start with “return” or “:”.";
        case "模块别名不能包含“·”。": return "A module alias cannot contain “·”.";
        case "“比”字句应以“大”或“小”收尾。": return "A “compare” expression must end with “greater” or “less”.";
        case "“不比”句应以“大”或“小”收尾。": return "A negated comparison must end with “greater” or “less”.";
        case "这里应为一个表达式。": return "An expression is required here.";
        case "函数调用缺少右括号。": return "The function call is missing its closing parenthesis.";
        case "“表”之后应写冒号。": return "A table literal must be followed by a colon.";
        case "“以”字句应以“求”引出函数名。": return "A “with … call …” expression must use “call” before the function name.";
        case "分支之后应写句号或分号收束。": return "A branch must be closed with a period or semicolon.";
        case "分支缺少收组标点。": return "A branch is missing its closing punctuation.";
        case "分支应以句号或分号收束。": return "A branch must be closed with a period or semicolon.";
        case "日文语句应以“。”“、”或“；”结束。": return "A Japanese statement must end with “。”, “、”, or “；”.";
        case "関数定義只能位于顶层。": return "A function definition can only appear at top level.";
        case "導入只能位于顶层。": return "An import can only appear at top level.";
        case "英文函数应写成“function 名称（参数）：”。": return "An English function must be written “function name(parameters):”.";
        case "伪中国语分支缺少收组标点。": return "A pseudo-Chinese branch is missing its closing punctuation.";
        case "伪中国语分支应以句号收束。": return "A pseudo-Chinese branch must end with a period.";
        case "日文语句缺少助词或句末标点。": return "The Japanese statement is missing a particle or final punctuation.";
        case "日文声明的左侧应为名称。": return "The left side of a Japanese declaration must be a name.";
        case "日文声明缺少初值或类型。": return "A Japanese declaration needs an initial value or a type.";
        case "赋值语句的左侧应为名称。": return "The left side of an assignment must be a name.";
        case "计数循环的变量应为名称。": return "The loop variable of a counting loop must be a name.";
        case "日文述語缺少“に設定する”“出力する”或“返す”。": return "A Japanese predicate needs “に設定する”, “出力する”, or “返す”.";
        case "日文比较缺少“より”“以上”或“以下”。": return "A Japanese comparison needs “より”, “以上”, or “以下”.";
        case "日文分支缺少收组标点。": return "A Japanese branch is missing its closing punctuation.";
        case "日文分支应以句号收束。": return "A Japanese branch must end with a period.";
        default:
            break;
    }

    // 带名称或片段的消息
    if (auto m = 说明.matchFirst(r"^无法识别的字符“(.+)”。请使用当前语言支持的标点。$"))
        return "Unrecognized character \"" ~ m[1] ~ "\". Use punctuation supported by the current language.";
    if (auto m = 说明.matchFirst(r"^无法识别的字符“(.+)”。$"))
        return "Unrecognized character \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^无法解析中文数字“(.+)”。$"))
        return "Cannot parse the Chinese numeral \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^无法解析数字“(.+)”。$"))
        return "Cannot parse the number \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型标注应以“(.+)”开始。$"))
        return "A type annotation must start with \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型标注缺少右半“(.+)”。$"))
        return "The type annotation is missing its closing \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^未知类型“(.+)”。$"))
        return "Unknown type \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^名称“(.+)”与关键字冲突。$"))
        return "The name \"" ~ m[1] ~ "\" conflicts with a keyword.";
    if (auto m = 说明.matchFirst(r"^名称“(.+)”是关键字“(.+)”的开头，容易混淆。$"))
        return "The name \"" ~ m[1] ~ "\" is a prefix of the keyword \"" ~ m[2] ~ "\" and is ambiguous.";
    if (auto m = 说明.matchFirst(r"^名称不得包含“(.+)”。$"))
        return "A name cannot contain \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^名称“(.+)”在同一作用域内重复声明。$"))
        return "The name \"" ~ m[1] ~ "\" is declared more than once in the same scope.";
    if (auto m = 说明.matchFirst(r"^名称“(.+)”与已定义的函数同名。$"))
        return "The name \"" ~ m[1] ~ "\" is already used by a function.";
    if (auto m = 说明.matchFirst(r"^函数“(.+)”已经定义。$"))
        return "The function \"" ~ m[1] ~ "\" is already defined.";
    if (auto m = 说明.matchFirst(r"^函数名“(.+)”与内置函数冲突。$"))
        return "The function name \"" ~ m[1] ~ "\" conflicts with a built-in function.";
    if (auto m = 说明.matchFirst(r"^函数名“(.+)”与已声明的变量同名。$"))
        return "The function name \"" ~ m[1] ~ "\" is already used by a variable.";
    if (auto m = 说明.matchFirst(r"^函数“(.+)”需要 (\d+) 个实参，却得到 (\d+) 个。$"))
        return "The function \"" ~ m[1] ~ "\" expects " ~ m[2] ~ " argument(s), but received " ~ m[3] ~ ".";
    if (auto m = 说明.matchFirst(r"^没有名为“(.+)”的函数。$"))
        return "No function named \"" ~ m[1] ~ "\" exists.";
    if (auto m = 说明.matchFirst(r"^函数“(.+)”在多个模块中定义：(.+)。请写完整限定名。$"))
        return "The function \"" ~ m[1] ~ "\" is defined in multiple modules: " ~ m[2] ~ ". Use a fully qualified name.";
    if (auto m = 说明.matchFirst(r"^语句不能以“(.+)”开头。$"))
        return "A statement cannot start with \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^声明空表应写“设(.+)为表。”$"))
        return "To declare an empty table, write “let " ~ m[1] ~ " = table.”.";
    if (auto m = 说明.matchFirst(r"^“令”之后应写“为”或“等于”。$"))
        return "After “set”, write “=” or “equals”.";
    if (auto m = 说明.matchFirst(r"^未定义的名称“(.+)”。$"))
        return "Undefined name \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^找不到模块《(.+)》。$"))
        return "Cannot find module <" ~ m[1] ~ ">.";
    if (auto m = 说明.matchFirst(r"^模块《(.+)》出现循环引用。$"))
        return "Module <" ~ m[1] ~ "> is imported cyclically.";
    if (auto m = 说明.matchFirst(r"^模块名《(.+)》对应不同的文件。$"))
        return "The module name <" ~ m[1] ~ "> refers to different files.";
    if (auto m = 说明.matchFirst(r"^模块别名“(.+)”对应不同的文件。$"))
        return "The module alias \"" ~ m[1] ~ "\" refers to different files.";
    if (auto m = 说明.matchFirst(r"^无法读取模块《(.+)》。$"))
        return "Cannot read module <" ~ m[1] ~ ">.";
    if (auto m = 说明.matchFirst(r"^模块《(.+)》只能包含函数定义与引用。$"))
        return "Module <" ~ m[1] ~ "> may only contain function definitions and imports.";
    if (auto m = 说明.matchFirst(r"^模块《(.+)》中的函数“(.+)”与已声明的变量同名。$"))
        return "The function \"" ~ m[2] ~ "\" in module <" ~ m[1] ~ "> is already used by a variable.";
    if (auto m = 说明.matchFirst(r"^模块名《(.+)》中“·”两侧应写名称。$"))
        return "In module name <" ~ m[1] ~ ">, names must appear on both sides of “·”.";
    if (auto m = 说明.matchFirst(r"^模块名《(.+)》含有非法路径片段“(.+)”。$"))
        return "Module name <" ~ m[1] ~ "> contains invalid path segment \"" ~ m[2] ~ "\".";
    if (auto m = 说明.matchFirst(r"^表达式不能以“(.+)”开头。$"))
        return "An expression cannot start with \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^函数“(.+)”应写成“(.+)（……）”。$"))
        return "The function \"" ~ m[1] ~ "\" must be written \"" ~ m[2] ~ "(…)\".";
    if (auto m = 说明.matchFirst(r"^函数“(.+)”应写成“以……求(.+)”“……的(.+)”或“求(.+)”。$"))
        return "The function \"" ~ m[1] ~ "\" must be called with “call …”, “… of …”, or “call " ~ m[1] ~ "”.";
    if (auto m = 说明.matchFirst(r"^篇章连接词“(.+)”之后应写逗号。$"))
        return "The discourse connective \"" ~ m[1] ~ "\" must be followed by a comma.";
    if (auto m = 说明.matchFirst(r"^未知的日文比较词“(.+)”。$"))
        return "Unknown Japanese comparison word \"" ~ m[1] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：变量“(.+)”声明为“(.+)”，却得到“(.+)”。$"))
        return "Type mismatch: variable \"" ~ m[1] ~ "\" is declared as \"" ~ m[2] ~ "\", but received \"" ~ m[3] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：函数“(.+)”的第 (\d+) 个参数应为“(.+)”，却得到“(.+)”。$"))
        return "Type mismatch: argument " ~ m[2] ~ " of function \"" ~ m[1] ~ "\" should be \"" ~ m[3] ~ "\", but received \"" ~ m[4] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：“(.+)”的第 (\d+) 个参数应为“(.+)”，却得到“(.+)”。$"))
        return "Type mismatch: argument " ~ m[2] ~ " of \"" ~ m[1] ~ "\" should be \"" ~ m[3] ~ "\", but received \"" ~ m[4] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：(.+)的第 (\d+) 个参数应为“(.+)”，却得到“(.+)”。$"))
        return "Type mismatch: argument " ~ m[2] ~ " of " ~ m[1] ~ " should be \"" ~ m[3] ~ "\", but received \"" ~ m[4] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：“(.+)”的第 (\d+) 个参数应为“(.+)”或“(.+)”，却得到“(.+)”。$"))
        return "Type mismatch: argument " ~ m[2] ~ " of \"" ~ m[1] ~ "\" should be \"" ~ m[3] ~ "\" or \"" ~ m[4] ~ "\", but received \"" ~ m[5] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：“(.+)”需要两个数，或至少一个文或表，却得到“(.+)”和“(.+)”。$"))
        return "Type mismatch: \"" ~ m[1] ~ "\" needs two numbers, or at least one text or table, but received \"" ~ m[2] ~ "\" and \"" ~ m[3] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：比较大小需要数或文，却得到“(.+)”和“(.+)”。$"))
        return "Type mismatch: comparison needs numbers or texts, but received \"" ~ m[1] ~ "\" and \"" ~ m[2] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：(.+)需要数，却得到“(.+)”。$"))
        return "Type mismatch: " ~ m[1] ~ " needs a number, but received \"" ~ m[2] ~ "\".";
    if (auto m = 说明.matchFirst(r"^类型不匹配：(.+)需要表，却得到“(.+)”。$"))
        return "Type mismatch: " ~ m[1] ~ " needs a table, but received \"" ~ m[2] ~ "\".";

    return 说明;
}

private string 英文诊断(string 说明)
{
    auto 文本 = 英文诊断原文(说明);
    immutable string[string] 类型名 = [
        "数": "number",
        "文": "text",
        "真伪": "boolean",
        "表": "table",
        "空": "null",
        "任意": "any",
    ];
    foreach (中文, 英文; 类型名)
        文本 = 文本.replace("\"" ~ 中文 ~ "\"", "\"" ~ 英文 ~ "\"");
    return 文本;
}

private string 日文诊断(string 说明)
{
    if (auto m = 说明.matchFirst(r"^未定义的名称“(.+)”。$"))
        return "名前「" ~ m[1] ~ "」は定義されていません。";
    if (auto m = 说明.matchFirst(r"^没有名为“(.+)”的函数。$"))
        return "関数「" ~ m[1] ~ "」は見つかりません。";
    if (auto m = 说明.matchFirst(r"^找不到模块《(.+)》。$"))
        return "モジュール《" ~ m[1] ~ "》が見つかりません。";
    if (auto m = 说明.matchFirst(r"^名称“(.+)”在同一作用域内重复声明。$"))
        return "名前「" ~ m[1] ~ "」が同じスコープで重複して宣言されています。";
    if (auto m = 说明.matchFirst(r"^类型不匹配：变量“(.+)”声明为“(.+)”，却得到“(.+)”。$"))
        return "型の不一致：変数「" ~ m[1] ~ "」は「" ~ m[2] ~ "」として宣言されていますが、「" ~ m[3] ~ "」を受け取りました。";
    return 说明;
}

private string 伪中国诊断(string 说明)
{
    if (auto m = 说明.matchFirst(r"^未定义的名称“(.+)”。$"))
        return "未定義之名「" ~ m[1] ~ "」。";
    if (auto m = 说明.matchFirst(r"^没有名为“(.+)”的函数。$"))
        return "無名為「" ~ m[1] ~ "」之函數。";
    if (auto m = 说明.matchFirst(r"^找不到模块《(.+)》。$"))
        return "找不到模組《" ~ m[1] ~ "》。";
    if (auto m = 说明.matchFirst(r"^名称“(.+)”在同一作用域内重复声明。$"))
        return "名稱「" ~ m[1] ~ "」在同一作用域內重複宣告。";
    if (auto m = 说明.matchFirst(r"^类型不匹配：变量“(.+)”声明为“(.+)”，却得到“(.+)”。$"))
        return "類型不符：變數「" ~ m[1] ~ "」宣告為「" ~ m[2] ~ "」，卻得到「" ~ m[3] ~ "」。";
    return 说明;
}
