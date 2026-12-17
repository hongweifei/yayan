module 后端.中间表示.指令.元数据与属性;

import 后端.中间表示.指令.定义与工厂 : 操作码;

/// 操作码的唯一分类。
enum 操作码类别 : ubyte
{
    数据,
    算术,
    浮点,
    转换,
    内存平台,
    装箱值,
    调用,
    控制
}

/// 指令中需要随模块合并或链接重定位的索引域。
enum 操作码索引域 : ubyte
{
    无,
    函数,
    外部,
    全局,
    文本
}

/// 操作码的集中元数据与结构性属性，供转储、校验、合并与优化使用。
struct 操作码属性
{
    操作码类别 类别;
    操作码索引域 索引域;
    string 名称;
    /// 执行后不会顺序执行后续指令。
    bool 是否终止;
    /// 存在非顺序控制流目标。
    bool 是否分支;
    /// 调用内部、外部函数或系统调用。
    bool 是否调用;
    /// 不访问内存或装箱值槽且不产生控制流副作用的纯字运算。
    bool 是否纯字运算;
    /// 在结果未被使用时可以安全删除。
    bool 可删除;
    /// 读取外部内存。
    bool 是否读内存;
    /// 写入外部内存。
    bool 是否写内存;
    /// 访问槽地址、全局地址、文本地址或读写内存。
    bool 是否访问地址槽;
}

private immutable 操作码属性[操作码.返回 + 1] 操作码属性表 =
[
    操作码属性(操作码类别.数据, 操作码索引域.无, "立即数", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.数据, 操作码索引域.无, "复制字", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.数据, 操作码索引域.无, "取槽地址", false, false, false, false, true, false, false, true),
    操作码属性(操作码类别.数据, 操作码索引域.全局, "取全局地址", false, false, false, false, true, false, false, true),
    操作码属性(操作码类别.数据, 操作码索引域.文本, "取文本对象", false, false, false, false, true, false, false, true),

    操作码属性(操作码类别.算术, 操作码索引域.无, "字加", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字减", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字乘", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字除", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字余", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字按位与", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字按位或", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字按位异或", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字取反", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字左移", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字右移", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.算术, 操作码索引域.无, "字比较", false, false, false, true, true, false, false, false),

    操作码属性(操作码类别.转换, 操作码索引域.无, "符号扩展", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.转换, 操作码索引域.无, "零扩展", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.转换, 操作码索引域.无, "截断", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.转换, 操作码索引域.无, "整数转浮点", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.转换, 操作码索引域.无, "浮点转整数", false, false, false, true, true, false, false, false),

    操作码属性(操作码类别.浮点, 操作码索引域.无, "浮点加", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.浮点, 操作码索引域.无, "浮点减", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.浮点, 操作码索引域.无, "浮点乘", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.浮点, 操作码索引域.无, "浮点除", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.浮点, 操作码索引域.无, "浮点余", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.浮点, 操作码索引域.无, "浮点幂", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.浮点, 操作码索引域.无, "浮点负", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.浮点, 操作码索引域.无, "浮点比较", false, false, false, true, true, false, false, false),

    操作码属性(操作码类别.内存平台, 操作码索引域.无, "读内存", false, false, false, false, false, true, false, true),
    操作码属性(操作码类别.内存平台, 操作码索引域.无, "写内存", false, false, false, false, false, false, true, true),
    操作码属性(操作码类别.内存平台, 操作码索引域.无, "端口读", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.内存平台, 操作码索引域.无, "端口写", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.内存平台, 操作码索引域.无, "内存屏障", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.内存平台, 操作码索引域.无, "系统调用", false, false, true, false, false, false, false, true),

    操作码属性(操作码类别.装箱值, 操作码索引域.无, "值搬运", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.装箱值, 操作码索引域.文本, "值置文", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.装箱值, 操作码索引域.无, "值置空", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.装箱值, 操作码索引域.无, "值置真伪", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.装箱值, 操作码索引域.无, "值置标签", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.装箱值, 操作码索引域.无, "值取标签", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.装箱值, 操作码索引域.无, "值取辅助", false, false, false, true, true, false, false, false),
    操作码属性(操作码类别.装箱值, 操作码索引域.无, "值取载荷", false, false, false, true, true, false, false, false),

    操作码属性(操作码类别.调用, 操作码索引域.函数, "调用原始", false, false, true, false, false, false, false, false),
    操作码属性(操作码类别.调用, 操作码索引域.函数, "调用值", false, false, true, false, false, false, false, false),
    操作码属性(操作码类别.调用, 操作码索引域.外部, "调用外部", false, false, true, false, false, false, false, false),

    操作码属性(操作码类别.控制, 操作码索引域.无, "跳转", false, true, false, false, false, false, false, false),
    操作码属性(操作码类别.控制, 操作码索引域.无, "条件真跳转", false, true, false, false, false, false, false, false),
    操作码属性(操作码类别.控制, 操作码索引域.无, "条件假跳转", false, true, false, false, false, false, false, false),
    操作码属性(操作码类别.控制, 操作码索引域.无, "标号", false, false, false, false, false, false, false, false),
    操作码属性(操作码类别.控制, 操作码索引域.无, "返回", true, false, false, false, false, false, false, false)
];

/// 取操作码的完整属性。
const(操作码属性) 取操作码属性(操作码 操作)
{
    return 操作码属性表[cast(size_t) 操作];
}

操作码类别 取操作码类别(操作码 操作)
{
    return 取操作码属性(操作).类别;
}

string 操作码文本(操作码 操作)
{
    return 取操作码属性(操作).名称;
}

操作码索引域 取操作码索引域(操作码 操作)
{
    return 取操作码属性(操作).索引域;
}

bool 是终止操作码(操作码 操作) { return 取操作码属性(操作).是否终止; }
bool 是分支操作码(操作码 操作) { return 取操作码属性(操作).是否分支; }
bool 是调用操作码(操作码 操作) { return 取操作码属性(操作).是否调用; }
bool 是纯字运算操作码(操作码 操作) { return 取操作码属性(操作).是否纯字运算; }
bool 可删除操作码(操作码 操作) { return 取操作码属性(操作).可删除; }
bool 是读内存操作码(操作码 操作) { return 取操作码属性(操作).是否读内存; }
bool 是写内存操作码(操作码 操作) { return 取操作码属性(操作).是否写内存; }
bool 访问地址槽操作码(操作码 操作) { return 取操作码属性(操作).是否访问地址槽; }
