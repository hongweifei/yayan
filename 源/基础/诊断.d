module 基础.诊断;

import std.format : format;

/// 带位置的编译错误。消息格式与命令行输出保持一致。
class 编译错误 : Exception
{
    int 行;
    int 列;
    string 说明;

    this(int 行, int 列, string 说明)
    {
        super(format("第 %d 行第 %d 列：%s", 行, 列, 说明));
        this.行 = 行;
        this.列 = 列;
        this.说明 = 说明;
    }
}

/// 在指定位置抛出编译错误。
void 抛错(int 行, int 列, string 说明)
{
    throw new 编译错误(行, 列, 说明);
}
