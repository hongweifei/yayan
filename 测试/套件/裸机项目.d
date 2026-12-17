module 测试.套件.裸机项目;

import std.algorithm : canFind, splitter;
import std.file : exists, isFile, mkdirRecurse, read;
import std.path : buildPath, dirName;
import std.process : environment;
import std.stdio : writeln;

import 测试.支持;
import 测试.格式校验 : ELF机器类型, 校验ELF;

version (Windows)
    enum 测试可执行后缀 = ".exe";
else
    enum 测试可执行后缀 = "";

version (Windows)
    enum 测试路径分隔 = ';';
else
    enum 测试路径分隔 = ':';

private string 测试取环境(string[] 名称)
{
    foreach (名称项; 名称)
    {
        auto 值 = environment.get(名称项);
        if (值.length > 0)
            return 值;
    }
    return "";
}

private bool 测试是文件(string 路径)
{
    return 路径.length > 0 && exists(路径) && isFile(路径);
}

private string 测试查找程序(string 名)
{
    auto 路径 = environment.get("PATH");
    if (路径.length == 0)
        return "";
    auto 文件名 = 名 ~ 测试可执行后缀;
    foreach (目录; 路径.splitter(测试路径分隔))
    {
        auto 当前 = 目录;
        if (当前.length >= 2 && 当前[0] == '"' && 当前[$ - 1] == '"')
            当前 = 当前[1 .. $ - 1];
        if (当前.length == 0)
            continue;
        auto 候选 = buildPath(当前, 文件名);
        if (测试是文件(候选))
            return 候选;
    }
    return "";
}

private string 测试Limine可执行()
{
    auto 指定 = 测试取环境(["YAYAN_LIMINE", "雅言LIMINE"]);
    if (指定.length > 0)
    {
        if (测试是文件(指定))
            return 指定;
        return buildPath(指定, "limine" ~ 测试可执行后缀);
    }
    version (Windows)
        auto 默认目录 = `C:\BuildTools\limine`;
    else
        auto 默认目录 = "/usr/local/share/limine";
    auto 默认程序 = buildPath(默认目录, "limine" ~ 测试可执行后缀);
    if (测试是文件(默认程序))
        return 默认程序;
    auto 路径程序 = 测试查找程序("limine");
    return 路径程序.length > 0 ? 路径程序 : 默认程序;
}

private string 测试Xorriso路径()
{
    auto 指定 = 测试取环境(["YAYAN_XORRISO", "雅言XORRISO"]);
    if (指定.length > 0)
        return 指定;
    auto 程序 = 测试查找程序("xorriso");
    if (程序.length > 0)
        return 程序;
    version (Windows)
        return `C:\BuildTools\xorriso\xorriso.exe`;
    else
        return "";
}

private string 测试QEMU路径()
{
    auto 指定 = 测试取环境(["YAYAN_QEMU", "雅言QEMU"]);
    if (指定.length > 0)
        return 指定;
    auto 程序 = 测试查找程序("qemu-system-x86_64");
    if (程序.length > 0)
        return 程序;
    version (Windows)
    {
        auto 已知 = `C:\Program Files\qemu\qemu-system-x86_64.exe`;
        if (测试是文件(已知))
            return 已知;
    }
    return "";
}

private bool 测试Limine可用()
{
    auto limine = 测试Limine可执行();
    if (!测试是文件(limine))
        return false;
    auto 目录 = dirName(limine);
    foreach (名称; ["limine-bios-cd.bin", "limine-bios.sys", "limine-uefi-cd.bin"])
    {
        if (!测试是文件(buildPath(目录, 名称)))
            return false;
    }
    return true;
}

private bool 测试Xorriso可用()
{
    return 测试是文件(测试Xorriso路径());
}

private bool 测试打包可用()
{
    return 测试Limine可用() && 测试Xorriso可用();
}

private bool 测试QEMU可用()
{
    return 测试是文件(测试QEMU路径());
}

private void 创建裸机项目(string 根, string 名称)
{
    mkdirRecurse(buildPath(根, "源"));
    写文本(buildPath(根, "源", "主程序.雅"), `输出“你好裸机”。` ~ "\n");
    写文本(buildPath(根, "测试", "主程序.雅"), `以假求断言。` ~ "\n");
    写文本(buildPath(根, "项目.json"),
        `{` ~ "\n" ~
        `  "项目": { "名称": "` ~ 名称 ~ `", "入口": "源/主程序.雅" },` ~ "\n" ~
        `  "测试": { "入口": "测试/主程序.雅" }` ~ "\n" ~
        `}` ~ "\n");
}

void 测试裸机项目()
{
    const limine可用 = 测试Limine可用();
    const xorriso可用 = 测试Xorriso可用();
    const qemu可用 = 测试QEMU可用();
    const 打包可用 = 测试打包可用();
    const 运行可用 = 打包可用 && qemu可用;
    writeln("裸机项目测试：Limine=", limine可用 ? "可用" : "不可用",
        "，xorriso=", xorriso可用 ? "可用" : "不可用",
        "，QEMU=", qemu可用 ? "可用" : "不可用", "。");

    const 根 = buildPath(临时, "裸机项目");
    创建裸机项目(根, "裸机项目");
    const 内核 = buildPath(根, "构建", "裸机项目.elf");
    const 镜像 = buildPath(根, "构建", "裸机项目.iso");

    const 构建 = 运行项目(根, "构建", ["--目标", "裸机"]);
    auto 字节 = cast(const(ubyte)[]) [];
    if (内核.exists)
        字节 = cast(const(ubyte)[]) read(内核);
    auto 检查 = 校验ELF(字节);
    断言(构建.码 == 0 && 内核.exists && 检查.通过() &&
         检查.文件类型 == 2 && 检查.机器类型 == ELF机器类型.x86_64 &&
         检查.入口地址 >= 0xffff_ffff_8000_0000UL &&
         构建.输出.canFind("已生成可执行文件"),
         "裸机项目：项目构建应生成高地址 x86_64 ELF64");
    if (打包可用)
        断言(镜像.exists && 构建.输出.canFind("已生成裸机镜像"),
             "裸机项目：打包工具齐全时构建应生成 ISO 镜像");
    else
        断言(!镜像.exists && 构建.输出.canFind("未找到"),
             "裸机项目：缺少打包工具时构建应提示并只产出 ELF");

    const 缓存构建 = 运行项目(根, "构建", ["--目标", "裸机"]);
    断言(缓存构建.码 == 0 && 缓存构建.输出.canFind("已是最新") &&
         !缓存构建.输出.canFind("已生成裸机镜像"),
         "裸机项目：输入未变时应复用缓存且不重复打包");

    if (运行可用)
    {
        const 运行 = 运行项目(根, "运行", ["--目标", "裸机"]);
        断言(运行.码 == 0 && 运行.输出.canFind("你好裸机"),
             "裸机项目：运行应通过 QEMU 启动并输出串口内容");
        const 测试 = 运行项目(根, "测试", ["--目标", "裸机"]);
        断言(测试.码 == 2 && 测试.输出.canFind("[R4001]"),
             "裸机项目：测试断言失败应通过 QEMU 返回退出码 2");
    }
    if (打包可用)
    {
        string[string] 无Qemu环境 = environment.toAA;
        无Qemu环境["YAYAN_QEMU"] = buildPath(临时, "不存在的QEMU程序");
        const 无Qemu运行 = 执行带环境([雅言, "运行", "--目标", "裸机"],
            无Qemu环境, 根);
        断言(无Qemu运行.码 == 1 && 无Qemu运行.输出.canFind("QEMU"),
             "裸机项目：缺少 QEMU 时运行应返回 1 并报告");
    }

    写文本(buildPath(根, "源", "主程序.雅"), `输出“修改后裸机”。` ~ "\n");
    const 源变更构建 = 运行项目(根, "构建", ["--目标", "裸机"]);
    断言(源变更构建.码 == 0 && 源变更构建.输出.canFind("已生成可执行文件") &&
         !源变更构建.输出.canFind("已是最新"),
         "裸机项目：源变化后应重新生成裸机产物");
    if (打包可用)
        断言(源变更构建.输出.canFind("已生成裸机镜像") && 镜像.exists,
             "裸机项目：源变化后应重新打包 ISO");

    const 缺根 = buildPath(临时, "裸机缺工具项目");
    创建裸机项目(缺根, "裸机缺工具");
    const 缺内核 = buildPath(缺根, "构建", "裸机缺工具.elf");
    const 缺镜像 = buildPath(缺根, "构建", "裸机缺工具.iso");
    string[string] 缺环境 = environment.toAA;
    缺环境["YAYAN_LIMINE"] = buildPath(临时, "不存在的Limine目录");
    缺环境["YAYAN_XORRISO"] = buildPath(临时, "不存在的xorriso程序");
    缺环境["YAYAN_QEMU"] = buildPath(临时, "不存在的QEMU程序");
    const 缺构建 = 执行带环境([雅言, "构建", "--目标", "裸机"], 缺环境, 缺根);
    断言(缺构建.码 == 0 && 缺内核.exists && !缺镜像.exists &&
         缺构建.输出.canFind("已生成可执行文件") && 缺构建.输出.canFind("未找到"),
         "裸机项目：缺少打包工具时构建仍应成功生成 ELF");
    const 缺缓存 = 执行带环境([雅言, "构建", "--目标", "裸机"], 缺环境, 缺根);
    断言(缺缓存.码 == 0 && 缺缓存.输出.canFind("已是最新"),
         "裸机项目：缺少打包工具时输入未变应复用 ELF 缓存");
    const 缺运行 = 执行带环境([雅言, "运行", "--目标", "裸机"], 缺环境, 缺根);
    断言(缺运行.码 == 1 && (缺运行.输出.canFind("缺少") ||
         缺运行.输出.canFind("找不到")) &&
         (缺运行.输出.canFind("Limine") || 缺运行.输出.canFind("xorriso")),
         "裸机项目：缺少打包工具时运行应返回 1 并提示缺失工具");
    const 缺测试 = 执行带环境([雅言, "测试", "--目标", "裸机"], 缺环境, 缺根);
    断言(缺测试.码 == 1 && (缺测试.输出.canFind("缺少") ||
         缺测试.输出.canFind("找不到")) &&
         (缺测试.输出.canFind("Limine") || 缺测试.输出.canFind("xorriso")),
         "裸机项目：缺少打包工具时测试应返回 1 并提示缺失工具");

    string[string] 改环境 = environment.toAA;
    改环境["YAYAN_LIMINE"] = buildPath(临时, "另一个不存在的Limine目录");
    改环境["YAYAN_XORRISO"] = 缺环境["YAYAN_XORRISO"];
    改环境["YAYAN_QEMU"] = 缺环境["YAYAN_QEMU"];
    const 工具变更构建 = 执行带环境([雅言, "构建", "--目标", "裸机"], 改环境, 缺根);
    断言(工具变更构建.码 == 0 && 工具变更构建.输出.canFind("已生成可执行文件") &&
         !工具变更构建.输出.canFind("已是最新"),
         "裸机项目：引导工具配置变化应使缓存失效");
}
