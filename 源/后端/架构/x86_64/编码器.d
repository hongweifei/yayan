module 后端.架构.x86_64.编码器;

/// x86_64 机器码编码器。只负责字节序列、常见指令编码与函数内局部标号回填，
/// 不依赖外部汇编器或 C 编译器。

enum 寄存器 : ubyte
{
    rax = 0,
    rcx = 1,
    rdx = 2,
    rbx = 3,
    rsp = 4,
    rbp = 5,
    rsi = 6,
    rdi = 7,
    r8 = 8,
    r9 = 9,
    r10 = 10,
    r11 = 11,
    r12 = 12,
    r13 = 13,
    r14 = 14,
    r15 = 15
}

/// Jcc/SETcc 条件码（低四位）。
enum 条件码 : ubyte
{
    溢出 = 0,
    无溢出 = 1,
    小于无符号 = 2,
    大于等于无符号 = 3,
    等于 = 4,
    不等于 = 5,
    小于等于无符号 = 6,
    大于无符号 = 7,
    负数 = 8,
    非负 = 9,
    奇偶 = 10,
    非奇偶 = 11,
    小于 = 12,
    大于等于 = 13,
    小于等于 = 14,
    大于 = 15
}

private struct 待修补跳转
{
    ulong 字段偏移;
    uint 目标标号;
}

struct 编码器
{
    ubyte[] 代码;
    private ulong[uint] 标号位置;
    private 待修补跳转[] 待修补跳转表;

    ulong 当前位置() const
    {
        return cast(ulong) 代码.length;
    }

    void 加字节(ubyte 值)
    {
        代码 ~= 值;
    }

    void 加数据(const(ubyte)[] 数据)
    {
        代码 ~= 数据;
    }

    void 加双字(uint 值)
    {
        foreach (i; 0 .. 4)
            代码 ~= cast(ubyte)((值 >> (8 * i)) & 0xFF);
    }

    void 加四字(ulong 值)
    {
        foreach (i; 0 .. 8)
            代码 ~= cast(ubyte)((值 >> (8 * i)) & 0xFF);
    }

    void 回填双字(ulong 偏移, uint 值)
    {
        if (偏移 + 4 > cast(ulong) 代码.length)
            throw new Exception("x86_64 编码器：双字回填超出代码范围。");
        foreach (i; 0 .. 4)
            代码[cast(size_t)(偏移 + i)] = cast(ubyte)((值 >> (8 * i)) & 0xFF);
    }

    void 回填四字(ulong 偏移, ulong 值)
    {
        if (偏移 + 8 > cast(ulong) 代码.length)
            throw new Exception("x86_64 编码器：四字回填超出代码范围。");
        foreach (i; 0 .. 8)
            代码[cast(size_t)(偏移 + i)] = cast(ubyte)((值 >> (8 * i)) & 0xFF);
    }

    void 修补相对32(ulong 字段偏移, ulong 目标偏移)
    {
        const long 差值 = cast(long) 目标偏移 - cast(long)(字段偏移 + 4);
        if (差值 < int.min || 差值 > int.max)
            throw new Exception("x86_64 编码器：相对位移超出 32 位范围。");
        回填双字(字段偏移, cast(uint) cast(int) 差值);
    }

    // 局部标号。
    void 清空标号()
    {
        标号位置 = null;
        待修补跳转表 = null;
    }

    void 定义标号(uint 标号)
    {
        if (标号 in 标号位置)
            throw new Exception("x86_64 编码器：标号重复定义。");
        标号位置[标号] = 当前位置();
    }

    void 解析标号()
    {
        foreach (跳转; 待修补跳转表)
        {
            auto 位置 = 跳转.目标标号 in 标号位置;
            if (位置 is null)
                throw new Exception("x86_64 编码器：跳转目标标号未定义。");
            修补相对32(跳转.字段偏移, *位置);
        }
        待修补跳转表 = null;
    }

    private uint 新标号计数 = 0;

    uint 新标号()
    {
        return 新标号计数++;
    }

    ulong 跳转标号(uint 标号)
    {
        auto 字段 = 发出跳转相对();
        待修补跳转表 ~= 待修补跳转(字段, 标号);
        return 字段;
    }

    ulong 条件跳转标号(ubyte 条件, uint 标号)
    {
        auto 字段 = 发出条件跳转相对(条件);
        待修补跳转表 ~= 待修补跳转(字段, 标号);
        return 字段;
    }

    // 基础前缀与 ModRM。
    private void 发射REX(bool w, bool r, bool x, bool b, bool 强制 = false)
    {
        const ubyte 值 = cast(ubyte)(0x40 | (w ? 8 : 0) | (r ? 4 : 0) |
            (x ? 2 : 0) | (b ? 1 : 0));
        if (值 != 0x40 || 强制)
            加字节(值);
    }

    private static bool 高寄存器(寄存器 值)
    {
        return cast(ubyte) 值 >= 8;
    }

    private static ubyte 低三位(寄存器 值)
    {
        return cast(ubyte) 值 & 7;
    }

    /// 写入 mod=10 disp32 的内存操作数；支持 rsp/rbp 与扩展寄存器。
    private void 写模址(ubyte 寄存器字段, 寄存器 基址, long 偏移)
    {
        if (偏移 < int.min || 偏移 > int.max)
            throw new Exception("x86_64 编码器：内存偏移超出 32 位有符号范围。");
        const ubyte 基址低 = cast(ubyte) 基址 & 7;
        const ubyte 字段低 = 寄存器字段 & 7;
        if (基址低 == 4)
        {
            加字节(cast(ubyte)(0x80 | (字段低 << 3) | 4));
            加字节(0x24); // SIB：无变址，基址 rsp/r12。
        }
        else
        {
            加字节(cast(ubyte)(0x80 | (字段低 << 3) | 基址低));
        }
        加双字(cast(uint) cast(int) 偏移);
    }

    // 数据传送。
    void 移动立即数(寄存器 目标, ulong 立即数)
    {
        const ubyte 高 = cast(ubyte) 目标;
        发射REX(true, false, false, 高 >= 8);
        加字节(cast(ubyte)(0xB8 + (高 & 7)));
        加四字(立即数);
    }

    void 移动立即数32(寄存器 目标, uint 立即数)
    {
        const ubyte 高 = cast(ubyte) 目标;
        发射REX(false, false, false, 高 >= 8);
        加字节(cast(ubyte)(0xB8 + (高 & 7)));
        加双字(立即数);
    }

    ulong 发出绝对64位地址占位(寄存器 目标)
    {
        const ulong 起始 = 当前位置();
        移动立即数(目标, 0);
        return 起始 + 2;
    }

    /// mov 目标, 来源。
    void 复制寄存器(寄存器 目标, 寄存器 来源)
    {
        发射REX(true, 高寄存器(来源), false, 高寄存器(目标));
        加字节(0x89);
        加字节(cast(ubyte)(0xC0 | (低三位(来源) << 3) | 低三位(目标)));
    }

    /// mov 目标, [基址 + 偏移]（64 位）。
    void 加载字(寄存器 目标, 寄存器 基址, long 偏移 = 0)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(基址));
        加字节(0x8B);
        写模址(低三位(目标), 基址, 偏移);
    }

    /// mov [基址 + 偏移], 来源（64 位）。
    void 存储字(寄存器 基址, long 偏移, 寄存器 来源)
    {
        发射REX(true, 高寄存器(来源), false, 高寄存器(基址));
        加字节(0x89);
        写模址(低三位(来源), 基址, 偏移);
    }

    /// mov 目标(32 位零扩展到 64), [基址 + 偏移]。
    void 加载双字零扩展(寄存器 目标, 寄存器 基址, long 偏移 = 0)
    {
        发射REX(false, 高寄存器(目标), false, 高寄存器(基址));
        加字节(0x8B);
        写模址(低三位(目标), 基址, 偏移);
    }

    void 加载字节零扩展(寄存器 目标, 寄存器 基址, long 偏移 = 0)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(基址));
        加字节(0x0F);
        加字节(0xB6);
        写模址(低三位(目标), 基址, 偏移);
    }

    void 加载字节符号扩展(寄存器 目标, 寄存器 基址, long 偏移 = 0)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(基址));
        加字节(0x0F);
        加字节(0xBE);
        写模址(低三位(目标), 基址, 偏移);
    }

    void 加载半字零扩展(寄存器 目标, 寄存器 基址, long 偏移 = 0)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(基址));
        加字节(0x0F);
        加字节(0xB7);
        写模址(低三位(目标), 基址, 偏移);
    }

    void 加载半字符号扩展(寄存器 目标, 寄存器 基址, long 偏移 = 0)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(基址));
        加字节(0x0F);
        加字节(0xBF);
        写模址(低三位(目标), 基址, 偏移);
    }

    void 加载双字符号扩展(寄存器 目标, 寄存器 基址, long 偏移 = 0)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(基址));
        加字节(0x63);
        写模址(低三位(目标), 基址, 偏移);
    }

    void 存储字节(寄存器 基址, long 偏移, 寄存器 来源)
    {
        const bool 强制 = 低三位(来源) >= 4;
        发射REX(false, 高寄存器(来源), false, 高寄存器(基址), 强制);
        加字节(0x88);
        写模址(低三位(来源), 基址, 偏移);
    }

    /// mov byte ptr [基址 + 偏移], 立即数。
    void 存储字节立即数(寄存器 基址, long 偏移, ubyte 立即数)
    {
        发射REX(false, false, false, 高寄存器(基址));
        加字节(0xC6);
        写模址(0, 基址, 偏移);
        加字节(立即数);
    }

    void 存储半字(寄存器 基址, long 偏移, 寄存器 来源)
    {
        加字节(0x66);
        发射REX(false, 高寄存器(来源), false, 高寄存器(基址));
        加字节(0x89);
        写模址(低三位(来源), 基址, 偏移);
    }

    void 存储双字(寄存器 基址, long 偏移, 寄存器 来源)
    {
        发射REX(false, 高寄存器(来源), false, 高寄存器(基址));
        加字节(0x89);
        写模址(低三位(来源), 基址, 偏移);
    }

    /// lea 目标, [基址 + 偏移]。
    void 取地址(寄存器 目标, 寄存器 基址, long 偏移 = 0)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(基址));
        加字节(0x8D);
        写模址(低三位(目标), 基址, 偏移);
    }

    // 整数算术与位运算。
    private void 二元操作(ubyte 操作码, 寄存器 目标, 寄存器 来源)
    {
        发射REX(true, 高寄存器(来源), false, 高寄存器(目标));
        加字节(操作码);
        加字节(cast(ubyte)(0xC0 | (低三位(来源) << 3) | 低三位(目标)));
    }

    void 加寄存器(寄存器 目标, 寄存器 来源)
    {
        二元操作(0x01, 目标, 来源);
    }

    void 减寄存器(寄存器 目标, 寄存器 来源)
    {
        二元操作(0x29, 目标, 来源);
    }

    void 与寄存器(寄存器 目标, 寄存器 来源)
    {
        二元操作(0x21, 目标, 来源);
    }

    void 或寄存器(寄存器 目标, 寄存器 来源)
    {
        二元操作(0x09, 目标, 来源);
    }

    void 异或寄存器(寄存器 目标, 寄存器 来源)
    {
        二元操作(0x31, 目标, 来源);
    }

    void 比较寄存器(寄存器 目标, 寄存器 来源)
    {
        二元操作(0x39, 目标, 来源);
    }

    void 测试寄存器(寄存器 目标, 寄存器 来源)
    {
        二元操作(0x85, 目标, 来源);
    }

    /// imul 目标, 来源。
    void 乘寄存器(寄存器 目标, 寄存器 来源)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(来源));
        加字节(0x0F);
        加字节(0xAF);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | 低三位(来源)));
    }

    void 取反寄存器(寄存器 目标)
    {
        发射REX(true, false, false, 高寄存器(目标));
        加字节(0xF7);
        加字节(cast(ubyte)(0xC0 | (2 << 3) | 低三位(目标)));
    }

    /// cqo：符号扩展 rax 到 rdx:rax。
    void 符号扩展累加器()
    {
        加字节(0x48);
        加字节(0x99);
    }

    void 清空数据寄存器()
    {
        加字节(0x31);
        加字节(0xD2);
    }

    /// div/idiv 64 位除数寄存器。
    void 除数(寄存器 除数, bool 有符号)
    {
        发射REX(true, false, false, 高寄存器(除数));
        加字节(0xF7);
        加字节(cast(ubyte)(0xC0 | ((有符号 ? 7 : 6) << 3) | 低三位(除数)));
    }

    void 清零寄存器(寄存器 目标)
    {
        发射REX(false, 高寄存器(目标), false, 高寄存器(目标));
        加字节(0x31);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | 低三位(目标)));
    }

    /// count 在 cl 中；类型 4=shl、5=shr、7=sar。
    void 移位寄存器(寄存器 目标, ubyte 类型)
    {
        发射REX(true, false, false, 高寄存器(目标));
        加字节(0xD3);
        加字节(cast(ubyte)(0xC0 | (类型 << 3) | 低三位(目标)));
    }

    void 左移立即数(寄存器 目标, ubyte 位数)
    {
        发射REX(true, false, false, 高寄存器(目标));
        加字节(0xC1);
        加字节(cast(ubyte)(0xC0 | (4 << 3) | 低三位(目标)));
        加字节(位数);
    }

    void 右移立即数(寄存器 目标, ubyte 位数)
    {
        发射REX(true, false, false, 高寄存器(目标));
        加字节(0xC1);
        加字节(cast(ubyte)(0xC0 | (5 << 3) | 低三位(目标)));
        加字节(位数);
    }

    void 算术右移立即数(寄存器 目标, ubyte 位数)
    {
        发射REX(true, false, false, 高寄存器(目标));
        加字节(0xC1);
        加字节(cast(ubyte)(0xC0 | (7 << 3) | 低三位(目标)));
        加字节(位数);
    }

    /// btc 目标, 位立即数。
    void 位翻转(寄存器 目标, ubyte 位)
    {
        发射REX(true, false, false, 高寄存器(目标));
        加字节(0x0F);
        加字节(0xBA);
        加字节(cast(ubyte)(0xC0 | (7 << 3) | 低三位(目标)));
        加字节(位);
    }

    // 条件码与扩展。
    void 条件置字节(寄存器 目标, ubyte 条件)
    {
        const ubyte 高 = cast(ubyte) 目标;
        发射REX(false, false, false, 高 >= 8, (高 & 7) >= 4);
        加字节(0x0F);
        加字节(cast(ubyte)(0x90 + 条件));
        加字节(cast(ubyte)(0xC0 | (高 & 7)));
    }

    void 零扩展字节自(寄存器 目标, 寄存器 来源)
    {
        const ubyte 源 = cast(ubyte) 来源;
        发射REX(false, 高寄存器(目标), false, 源 >= 8, (源 & 7) >= 4);
        加字节(0x0F);
        加字节(0xB6);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | 低三位(来源)));
    }

    void 零扩展半字自(寄存器 目标, 寄存器 来源)
    {
        发射REX(false, 高寄存器(目标), false, 高寄存器(来源));
        加字节(0x0F);
        加字节(0xB7);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | 低三位(来源)));
    }

    /// 32 位自传送使高 32 位清零。
    void 零扩展双字自(寄存器 目标)
    {
        发射REX(false, 高寄存器(目标), false, 高寄存器(目标));
        加字节(0x89);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | 低三位(目标)));
    }

    void 符号扩展字节自(寄存器 目标, 寄存器 来源)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(来源));
        加字节(0x0F);
        加字节(0xBE);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | 低三位(来源)));
    }

    void 符号扩展半字自(寄存器 目标, 寄存器 来源)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(来源));
        加字节(0x0F);
        加字节(0xBF);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | 低三位(来源)));
    }

    /// movsxd 目标, 来源低 32 位符号扩展。
    void 符号扩展双字自(寄存器 目标)
    {
        发射REX(true, 高寄存器(目标), false, 高寄存器(目标));
        加字节(0x63);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | 低三位(目标)));
    }

    void 与低字节(寄存器 目标, 寄存器 来源)
    {
        const ubyte 目的 = cast(ubyte) 目标;
        const ubyte 源 = cast(ubyte) 来源;
        发射REX(false, 源 >= 8, false, 目的 >= 8,
            (目的 & 7) >= 4 || (源 & 7) >= 4);
        加字节(0x20);
        加字节(cast(ubyte)(0xC0 | ((源 & 7) << 3) | (目的 & 7)));
    }

    void 或低字节(寄存器 目标, 寄存器 来源)
    {
        const ubyte 目的 = cast(ubyte) 目标;
        const ubyte 源 = cast(ubyte) 来源;
        发射REX(false, 源 >= 8, false, 目的 >= 8,
            (目的 & 7) >= 4 || (源 & 7) >= 4);
        加字节(0x08);
        加字节(cast(ubyte)(0xC0 | ((源 & 7) << 3) | (目的 & 7)));
    }

    // SSE2 双精度。
    /// movq xmm, r64。
    void 双精度到xmm(ubyte xmm, 寄存器 来源)
    {
        加字节(0x66);
        发射REX(true, xmm >= 8, false, 高寄存器(来源));
        加字节(0x0F);
        加字节(0x6E);
        加字节(cast(ubyte)(0xC0 | ((xmm & 7) << 3) | 低三位(来源)));
    }

    /// movq r64, xmm。
    void xmm到双精度(寄存器 目标, ubyte xmm)
    {
        加字节(0x66);
        发射REX(true, xmm >= 8, false, 高寄存器(目标));
        加字节(0x0F);
        加字节(0x7E);
        加字节(cast(ubyte)(0xC0 | ((xmm & 7) << 3) | 低三位(目标)));
    }

    private void xmm二元(ubyte 操作码, ubyte 目标, ubyte 来源)
    {
        加字节(0xF2);
        发射REX(false, 目标 >= 8, false, 来源 >= 8);
        加字节(0x0F);
        加字节(操作码);
        加字节(cast(ubyte)(0xC0 | ((目标 & 7) << 3) | (来源 & 7)));
    }

    void 双精度加(ubyte 目标, ubyte 来源)
    {
        xmm二元(0x58, 目标, 来源);
    }

    void 双精度减(ubyte 目标, ubyte 来源)
    {
        xmm二元(0x5C, 目标, 来源);
    }

    void 双精度乘(ubyte 目标, ubyte 来源)
    {
        xmm二元(0x59, 目标, 来源);
    }

    void 双精度除(ubyte 目标, ubyte 来源)
    {
        xmm二元(0x5E, 目标, 来源);
    }

    /// ucomisd 左, 右。
    void 双精度比较(ubyte 左, ubyte 右)
    {
        加字节(0x66);
        发射REX(false, 左 >= 8, false, 右 >= 8);
        加字节(0x0F);
        加字节(0x2E);
        加字节(cast(ubyte)(0xC0 | ((左 & 7) << 3) | (右 & 7)));
    }

    /// cvtsi2sd xmm, r64。
    void 整数转双精度(ubyte xmm, 寄存器 来源)
    {
        加字节(0xF2);
        发射REX(true, xmm >= 8, false, 高寄存器(来源));
        加字节(0x0F);
        加字节(0x2A);
        加字节(cast(ubyte)(0xC0 | ((xmm & 7) << 3) | 低三位(来源)));
    }

    /// cvttsd2si r64, xmm（向零截断）。
    void 双精度转整数截断(寄存器 目标, ubyte xmm)
    {
        加字节(0xF2);
        发射REX(true, 高寄存器(目标), false, xmm >= 8);
        加字节(0x0F);
        加字节(0x2C);
        加字节(cast(ubyte)(0xC0 | (低三位(目标) << 3) | (xmm & 7)));
    }

    // x87 辅助指令。
    private void x87内存(ubyte 寄存器字段, 寄存器 基址, long 偏移)
    {
        if (高寄存器(基址))
            发射REX(false, false, false, true);
        加字节(0xDD);
        写模址(寄存器字段, 基址, 偏移);
    }

    void x87加载(寄存器 基址, long 偏移)
    {
        x87内存(0, 基址, 偏移);
    }

    void x87存储弹出(寄存器 基址, long 偏移)
    {
        x87内存(3, 基址, 偏移);
    }

    /// fst m64fp，复制栈顶而不弹出。
    void x87存储(寄存器 基址, long 偏移)
    {
        x87内存(2, 基址, 偏移);
    }

    // 栈调整。
    void 减栈(ulong 字节数)
    {
        if (字节数 == 0)
            return;
        if (字节数 > uint.max)
            throw new Exception("x86_64 编码器：栈调整超出范围。");
        发射REX(true, false, false, false);
        加字节(0x81);
        加字节(0xEC);
        加双字(cast(uint) 字节数);
    }

    void 加栈(ulong 字节数)
    {
        if (字节数 == 0)
            return;
        if (字节数 > uint.max)
            throw new Exception("x86_64 编码器：栈调整超出范围。");
        发射REX(true, false, false, false);
        加字节(0x81);
        加字节(0xC4);
        加双字(cast(uint) 字节数);
    }

    // 控制转移与系统指令。
    ulong 发出调用相对()
    {
        加字节(0xE8);
        const ulong 字段 = 当前位置();
        加双字(0);
        return 字段;
    }

    ulong 发出跳转相对()
    {
        加字节(0xE9);
        const ulong 字段 = 当前位置();
        加双字(0);
        return 字段;
    }

    ulong 发出条件跳转相对(ubyte 条件)
    {
        加字节(0x0F);
        加字节(cast(ubyte)(0x80 + 条件));
        const ulong 字段 = 当前位置();
        加双字(0);
        return 字段;
    }

    /// call qword ptr [rip + disp32]。
    ulong 发出导入槽调用()
    {
        加字节(0xFF);
        加字节(0x15);
        const ulong 字段 = 当前位置();
        加双字(0);
        return 字段;
    }

    void 发出系统调用()
    {
        加字节(0x0F);
        加字节(0x05);
    }

    void 内存屏障()
    {
        加字节(0x0F);
        加字节(0xAE);
        加字节(0xF0);
    }

    void 端口读(ubyte 宽度)
    {
        if (宽度 == 1)
            加字节(0xEC); // in al, dx
        else if (宽度 == 4)
            加字节(0xED); // in eax, dx
        else
            throw new Exception("x86_64 编码器：端口读仅支持 1 或 4 字节。");
    }

    void 端口写(ubyte 宽度)
    {
        if (宽度 == 1)
            加字节(0xEE); // out dx, al
        else if (宽度 == 4)
            加字节(0xEF); // out dx, eax
        else
            throw new Exception("x86_64 编码器：端口写仅支持 1 或 4 字节。");
    }
}
