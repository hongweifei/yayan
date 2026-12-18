module 驱动.命令行;

import std.stdio;

import 公共.版本 : 版本号;
import 公共.构建模式 : 构建模式;
import 公共.目标模型 : 解析目标;
import 后端.接口.编译后端 : 后端标识, 解析后端标识;

/// 命令的英文写法与中文规范名。命令行两种写法都接受。
immutable string[string] 命令别名 = [
    "compile": "编译",
    "build": "构建",
    "run": "运行",
    "test": "测试",
    "clean": "清理",
    "lock": "锁定",
    "new": "新建",
    "check": "检查",
    "check-project": "检查项目",
    "transpile": "转译",
    "ast": "语法树",
    "version": "版本",
    "help": "帮助",
];

/// 把英文命令名解析为中文规范名；中文名原样返回。
string 规范命令名(string 名)
{
    auto 入口 = 名 in 命令别名;
    return 入口 ? *入口 : 名;
}

version (Windows)
{
    extern (Windows) int SetConsoleOutputCP(uint);
    extern (Windows) int SetConsoleCP(uint);
}

/// 把控制台输入输出切换为 UTF-8，保证中文源码与错误信息正常显示。
void 初始化控制台()
{
    version (Windows)
    {
        SetConsoleOutputCP(65001);
        SetConsoleCP(65001);
    }
}

void 打印帮助()
{
    writeln("雅言编译器 " ~ 版本号);
    writeln("");
    writeln("用法：");
    writeln("  雅言 编译 源文件（可选：-o 输出文件；--语言 中文|英文|日文；--目标 宿主|裸机；--后端 原生|LLVM；--调试；--发布）");
    writeln("  雅言 构建（可选：--清单 项目.json；--目标 宿主|裸机；--后端 原生|LLVM；--强制；--调试；--发布）");
    writeln("  雅言 运行（可选：--清单 项目.json；--目标 宿主|裸机；--后端 原生|LLVM；--强制；--调试；--发布；-- 程序参数）");
    writeln("  雅言 测试（可选：--清单 项目.json；--目标 宿主|裸机；--后端 原生|LLVM；--强制；--调试；--发布）");
    writeln("  雅言 清理（可选：--清单 项目.json）");
    writeln("  雅言 锁定（可选：--清单 项目.json）");
    writeln("  雅言 新建 项目名称");
    writeln("  雅言 检查 源文件（可选：--语言；--json）");
    writeln("  雅言 检查项目（可选：--清单 项目.json；--json）");
    writeln("  雅言 转译 源文件（可选：-o 输出文件；--语言；--目标 宿主|裸机；--调试；--发布；--最终）");
    writeln("  雅言 语法树 源文件（可选：--语言）");
    writeln("  雅言 版本");
    writeln("  雅言 帮助");
    writeln("");
    writeln("说明：");
    writeln("  “编译”把单个源文件编译为原生可执行文件，默认按中文前端分析。");
    writeln("  “构建”读取项目清单，编译项目入口。");
    writeln("  “运行”构建项目并运行产物，双横线之后的参数传给程序。");
    writeln("  “测试”构建并运行测试入口，以退出码判定结果。");
    writeln("  “--目标 裸机”生成 x86_64 裸机 ELF64；项目构建在工具齐全时附加生成 Limine ISO，运行与测试通过 QEMU 启动。");
    writeln("  裸机打包需要 Limine 与 xorriso，可用“雅言LIMINE”“雅言XORRISO”指定；运行需要“雅言QEMU”。");
    writeln("  “清理”删除项目构建目录。");
    writeln("  “锁定”解析项目依赖并写入项目锁文件。");
    writeln("  “新建”在当前目录创建项目骨架。");
    writeln("  “检查”分析单个源文件并执行类型检查，不生成可执行文件。");
    writeln("  “检查项目”分析项目内全部源文件，不生成可执行文件。");
    writeln("  “检查”与“检查项目”加“--json”时输出机器可读结果。");
    writeln("  “转译”默认输出用户程序未链接的中间表示文本，默认扩展名为 .ir；");
    writeln("  加“--最终”按完整流水线输出已合并、链接、校验与优化的最终中间表示。");
    writeln("  “语法树”输出归一后的语法树 JSON。");
    writeln("  “--后端 原生|LLVM”选择编译后端，英文写法为“--backend”；原生后端当前可用，LLVM 后端接口已就绪但尚未接入。");
    writeln("  “--调试”保留调试构建语义；“--发布”关闭断言；默认构建保留断言。");
    writeln("  源码语言可用“--语言”指定：中文、英文、日文。");
    writeln("  源文件首行也可写“#语言 中文”等指令覆盖默认语言。");
    writeln("  命令与选项也可以写英文：build、run、check-project、--manifest、--target bare、--debug、--final、--backend native。");
    writeln("  交叉编译目标写“--目标 系统-架构”：linux-x86_64、linux-aarch64、macos-x86_64、macos-arm64、windows-x86_64、windows-aarch64。");
}

struct 选项
{
    string 源文件;
    string 输出;
    string 语言 = "中文";
    string 目标 = "宿主";
    后端标识 后端 = 后端标识.原生;
    bool JSON;
    构建模式 模式;
    bool 最终;
}

选项 解析选项(string[] 参数, bool 允许JSON = false, bool 允许最终 = false,
    bool 允许后端 = false)
{
    选项 o;
    for (size_t i = 0; i < 参数.length; ++i)
    {
        auto a = 参数[i];
        if (a == "-o" || a == "--输出" || a == "--output")
        {
            if (i + 1 >= 参数.length)
                throw new Exception("“-o”之后应写输出文件名。");
            o.输出 = 参数[++i];
        }
        else if (a == "--语言" || a == "-l" || a == "--lang" || a == "--language")
        {
            if (i + 1 >= 参数.length)
                throw new Exception("“--语言”之后应写语言名称。");
            o.语言 = 参数[++i];
        }
        else if (a == "--目标" || a == "--target")
        {
            if (i + 1 >= 参数.length)
                throw new Exception("“--目标”之后应写目标名称。");
            auto 值 = 参数[++i];
            if (值 == "host")
                值 = "宿主";
            else if (值 == "bare")
                值 = "裸机";
            o.目标 = 解析目标(值).名;
        }
        else if (a == "--后端" || a == "--backend")
        {
            if (!允许后端)
                throw new Exception("“--后端”只用于编译命令。");
            if (i + 1 >= 参数.length)
                throw new Exception("“--后端”之后应写后端名称。");
            o.后端 = 解析后端标识(参数[++i]);
        }
        else if (a == "--调试" || a == "--发布" || a == "--debug" || a == "--release")
        {
            if (o.模式 != 构建模式.标准)
                throw new Exception("“--调试”与“--发布”不能同时使用。");
            o.模式 = (a == "--调试" || a == "--debug") ? 构建模式.调试 : 构建模式.发布;
        }
        else if (a == "--json")
        {
            if (!允许JSON)
                throw new Exception("“--json”只用于检查命令。");
            o.JSON = true;
        }
        else if (a == "--最终" || a == "--final")
        {
            if (!允许最终)
                throw new Exception("“--最终”只用于转译命令。");
            o.最终 = true;
        }
        else if (o.源文件.length == 0)
            o.源文件 = a;
        else
            throw new Exception("多余的参数“" ~ a ~ "”。");
    }
    if (o.源文件.length == 0)
        throw new Exception("请给出源文件。");
    return o;
}
