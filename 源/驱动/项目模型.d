module 驱动.项目模型;

/// 项目清单中的一条依赖声明。路径为相对声明方根目录解析后的绝对路径。
struct 依赖声明
{
    string 名称;
    string 路径;
    string 版本约束;
}

/// 已解析的依赖包。根目录、清单与模块路径均为绝对路径。
struct 依赖包
{
    string 名称;
    string 版本;
    string 根目录;
    string 清单;
    string 清单摘要;
    string[] 模块路径;
    string[] 依赖名;
    bool 公开全部 = true;
    string[] 公开模块;
}

/// 项目清单中的裸机配置。路径在读取项目后解析为绝对路径。
struct 裸机配置
{
    string 启动文件;
    string 平台文件;
    string 链接文件;
    string 引导文件;
    string[] C源文件;
    string[] 汇编源文件;
    string 堆兆字节;
}

/// 项目清单解析后的路径、配置与完整依赖图。所有路径均为绝对路径。
struct 项目配置
{
    string 根目录;
    string 清单;
    string 锁文件;
    string 名称;
    string 版本;
    string 入口;
    string 输出;
    string 测试入口;
    string 构建目录;
    裸机配置 裸机;
    string 语言 = "中文";
    string[] 模块路径;
    依赖声明[] 直接依赖;
    依赖包[string] 依赖表;
}
