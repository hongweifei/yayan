module 工具.打包.主程序;

import std.algorithm : canFind, sort;
import std.digest : toHexString;
import std.digest.sha : SHA256;
import std.file : SpanMode, copy, dirEntries, exists, mkdirRecurse, read, readText,
    remove, rmdirRecurse, thisExePath, write;
import std.path : buildPath, dirName;
import std.stdio : stderr, writeln;
import std.string : replace, strip;
import std.zip : ArchiveMember, CompressionMethod, ZipArchive;

import 公共.版本 : 版本号;
import 公共.目标模型 : 宿主目标, 目标名后缀;
import 公共.外部命令 : 临时目录环境, 执行命令;
import 公共.文件系统 : 复制目录树;

/// 打包选项：目标平台、外部提供的编译器可执行文件与版本号。
struct 打包选项
{
    string 目标;
    string 可执行;
    string 版本;
}

/// 解析“--目标”“--可执行”“--版本”三个选项。
打包选项 解析参数(string[] 参数)
{
    打包选项 选项;
    for (size_t i = 0; i < 参数.length; ++i)
    {
        auto 项 = 参数[i];
        if (项 == "--目标" || 项 == "--target")
        {
            if (i + 1 >= 参数.length)
                throw new Exception("“--目标”之后应写目标平台，例如 linux-x86_64。");
            选项.目标 = 参数[++i];
        }
        else if (项 == "--可执行" || 项 == "--binary")
        {
            if (i + 1 >= 参数.length)
                throw new Exception("“--可执行”之后应写编译器路径。");
            选项.可执行 = 参数[++i];
        }
        else if (项 == "--版本" || 项 == "--version")
        {
            if (i + 1 >= 参数.length)
                throw new Exception("“--版本”之后应写版本号。");
            选项.版本 = 参数[++i];
        }
        else
            throw new Exception("未知参数“" ~ 项 ~ "”。");
    }
    return 选项;
}

/// 取路径相对于根目录的一段，去掉开头的分隔符。
string 相对路径(string 路径, string 根)
{
    auto 相对 = 路径[根.length .. $];
    if (相对.length > 0 && (相对[0] == '/' || 相对[0] == '\\'))
        相对 = 相对[1 .. $];
    return 相对;
}

/// 把目录树加入压缩包，成员名写成“包名/相对路径”，分隔符统一为斜杠。
void 加入目录(ref ZipArchive 压缩包, string 根, string 包名)
{
    struct 待加入
    {
        string 成员名;
        string 路径;
    }
    待加入[] 清单;
    foreach (条目; dirEntries(根, SpanMode.depth))
    {
        if (条目.isDir)
            continue;
        清单 ~= 待加入((包名 ~ "/" ~ 相对路径(条目.name, 根)).replace("\\", "/"), 条目.name);
    }
    清单.sort!((甲, 乙) => 甲.成员名 < 乙.成员名);
    // ZipArchive 按成员 index 排序写出；显式编号以保持路径顺序与构建确定性。
    uint 序号 = 0;
    foreach (项; 清单)
    {
        auto 成员 = new ArchiveMember();
        成员.name = 项.成员名;
        成员.index = 序号++;
        成员.expandedData(cast(ubyte[]) read(项.路径));
        // 通用标志位第 11 位：成员名使用 UTF-8 编码，避免中文路径乱码。
        成员.flags |= 0x800;
        成员.compressionMethod = CompressionMethod.deflate;
        压缩包.addMember(成员);
    }
}

int main(string[] 参数)
{
    try
    {
        auto 选项 = 解析参数(参数[1 .. $]);
        auto 根 = dirName(dirName(thisExePath.dirName));

        auto 宿主 = 宿主目标();
        auto 目标 = 选项.目标.length > 0 ? 选项.目标 : 宿主.名;
        auto 后缀 = 目标名后缀(目标);
        auto 版本 = 选项.版本.length > 0 ? 选项.版本 : 版本号;
        bool 是宿主 = 目标 == 宿主.名;
        string 编译器;

        if (选项.可执行.length > 0)
        {
            编译器 = 选项.可执行;
            if (!exists(编译器))
                throw new Exception("找不到编译器可执行文件：" ~ 编译器);
        }
        else if (是宿主)
        {
            writeln("构建编译器……");
            // dub 的平台探测写到系统临时目录，权限受限时构建会失败；改写到工作区。
            auto 临时 = buildPath(根, "构建", "临时");
            auto 构建环境 = 临时目录环境(临时);
            执行命令(["dub", "build", "--build=release"], 根, "编译器构建失败", 构建环境);
            编译器 = buildPath(根, "构建", "雅言" ~ 后缀);
            if (!exists(编译器))
                throw new Exception("找不到编译器：" ~ 编译器);
        }
        else
            throw new Exception("打包“" ~ 目标 ~ "”需要该平台的编译器可执行文件。" ~
                "D 程序的交叉构建需要目标平台的 D 运行时，本机 LDC 只带本平台的运行时；" ~
                "请在该平台上运行本打包命令，或用“--可执行”指定该平台的编译器。");

        auto 名称 = "雅言-" ~ 版本 ~ "-" ~ 目标;
        auto 包 = buildPath(根, "发行", 名称);
        if (exists(包))
            rmdirRecurse(包);
        mkdirRecurse(包);
        writeln("组装发行包：", 包);

        copy(编译器, buildPath(包, "雅言" ~ 后缀));
        复制目录树(buildPath(根, "标准库"), buildPath(包, "标准库"));
        复制目录树(buildPath(根, "运行库", "雅言"), buildPath(包, "运行库", "雅言"));
        复制目录树(buildPath(根, "运行库", "平台"), buildPath(包, "运行库", "平台"));
        复制目录树(buildPath(根, "文档"), buildPath(包, "文档"));
        复制目录树(buildPath(根, "示例"), buildPath(包, "示例"));
        copy(buildPath(根, "README.md"), buildPath(包, "README.md"));

        auto 压缩包 = new ZipArchive();
        加入目录(压缩包, 包, 名称);
        auto 数据 = 压缩包.build();
        auto 压缩文件 = 包 ~ ".zip";
        write(压缩文件, 数据);
        SHA256 哈希;
        哈希.start();
        哈希.put(cast(const(ubyte)[]) 数据);
        auto 摘要 = toHexString(哈希.finish());
        write(压缩文件 ~ ".sha256", 摘要 ~ "  " ~ 名称 ~ ".zip\n");

        if (是宿主)
        {
            const 打包编译器 = buildPath(包, "雅言" ~ 后缀);
            执行命令([打包编译器, "版本"], 包, "打包后的编译器无法运行");
            执行命令([打包编译器, "检查", buildPath(包, "示例", "阶乘.雅")],
                包, "打包后的编译器无法解析标准库");
            const 冒烟目录 = buildPath(包, "构建");
            const 冒烟源 = buildPath(包, "冒烟.雅");
            const 冒烟程序 = buildPath(冒烟目录, "冒烟" ~ 后缀);
            scope (exit)
            {
                if (exists(冒烟源))
                    remove(冒烟源);
                if (exists(冒烟目录))
                    rmdirRecurse(冒烟目录);
            }
            write(冒烟源, "输出“打包冒烟”。\n");
            执行命令([打包编译器, "编译", 冒烟源, "-o", 冒烟程序], 包,
                "打包后的编译器无法编译程序");
            const 运行输出 = 执行命令([冒烟程序], 包,
                "打包后的编译器生成的程序无法运行");
            if (!运行输出.canFind("打包冒烟"))
                throw new Exception("打包后的编译器生成的程序输出不符合预期：" ~ 运行输出.strip);
        }
        else
            writeln("目标平台的编译器不能在本机运行，跳过冒烟检查。");

        writeln("发行包：", 压缩文件);
        writeln("校验和：", 摘要);
        return 0;
    }
    catch (Exception e)
    {
        stderr.writeln(e.msg);
        return 1;
    }
}
