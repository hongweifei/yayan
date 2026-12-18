module 驱动.项目.选项;

import 公共.目标模型 : 解析目标;
import 公共.构建模式 : 构建模式;
import 驱动.项目.依赖解析 : 读项目, 找项目清单;
import 驱动.项目模型 : 项目配置;
import 后端.接口.编译后端 : 后端标识, 解析后端标识;

struct 项目选项
{
    string 清单;
    string 目标 = "宿主";
    后端标识 后端 = 后端标识.原生;
    bool 已指定后端;
    bool 强制;
    bool JSON;
    string[] 程序参数;
    构建模式 模式;
}

项目选项 解析项目选项(string[] 参数, bool 允许程序参数, bool 允许JSON = false,
    bool 允许目标 = false)
{
    项目选项 选项;
    for (size_t i = 0; i < 参数.length; ++i)
    {
        auto 项 = 参数[i];
        if (项 == "--清单" || 项 == "--manifest")
        {
            if (i + 1 >= 参数.length)
                throw new Exception("“--清单”之后应写项目清单路径。");
            选项.清单 = 参数[++i];
        }
        else if (项 == "--目标" || 项 == "--target")
        {
            if (!允许目标)
                throw new Exception("“--目标”只用于构建、运行与测试。");
            if (i + 1 >= 参数.length)
                throw new Exception("“--目标”之后应写目标名称。");
            auto 值 = 参数[++i];
            if (值 == "host")
                值 = "宿主";
            else if (值 == "bare")
                值 = "裸机";
            选项.目标 = 解析目标(值).名;
        }
        else if (项 == "--后端" || 项 == "--backend")
        {
            if (!允许目标)
                throw new Exception("“--后端”只用于构建、运行与测试。");
            if (i + 1 >= 参数.length)
                throw new Exception("“--后端”之后应写后端名称。");
            选项.后端 = 解析后端标识(参数[++i]);
            选项.已指定后端 = true;
        }
        else if (项 == "--强制" || 项 == "--force")
            选项.强制 = true;
        else if (项 == "--调试" || 项 == "--发布" || 项 == "--debug" || 项 == "--release")
        {
            if (选项.模式 != 构建模式.标准)
                throw new Exception("“--调试”与“--发布”不能同时使用。");
            选项.模式 = (项 == "--调试" || 项 == "--debug") ? 构建模式.调试 : 构建模式.发布;
        }
        else if (项 == "--json")
        {
            if (!允许JSON)
                throw new Exception("“--json”只用于检查命令。");
            选项.JSON = true;
        }
        else if (允许程序参数 && 项 == "--")
        {
            选项.程序参数 = 参数[i + 1 .. $];
            break;
        }
        else
            throw new Exception("无法识别的项目参数“" ~ 项 ~ "”。");
    }
    return 选项;
}

项目配置 加载项目(string 清单, bool 校验锁 = true, bool 解析依赖 = true)
{
    return 读项目(清单.length > 0 ? 清单 : 找项目清单(), 校验锁, 解析依赖);
}
