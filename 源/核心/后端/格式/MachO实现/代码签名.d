module 后端.格式.MachO实现.代码签名;

import std.digest.sha : SHA256;
import 后端.格式.公共.字节缓冲;

/// 计算 SuperBlob + CodeDirectory + 页哈希数组的总长度。
ulong 签名总长度(ulong 代码限制, uint 页指数, string 标识符)
{
    const ulong 页大小 = 1UL << 页指数;
    const ulong 页数 = (代码限制 + 页大小 - 1) / 页大小;
    const ulong 哈希偏移 = 88 + 标识符.length + 1;
    const ulong 目录长度 = 哈希偏移 + 页数 * 32;
    return 20 + 目录长度;
}

private ubyte[32] 计算SHA256(const(ubyte)[] 数据)
{
    SHA256 哈希;
    哈希.start();
    哈希.put(数据);
    return 哈希.finish();
}

/// 生成大端 ad-hoc 代码签名：SuperBlob 含 SHA-256 CodeDirectory 与页面哈希。
ubyte[] 生成签名(const(ubyte)[] 文件前缀, ulong 代码限制,
    uint 页指数, string 标识符)
{
    const ulong 页大小 = 1UL << 页指数;
    const ulong 页数 = (代码限制 + 页大小 - 1) / 页大小;
    const uint 标识符偏移 = 88;
    const uint 哈希偏移 = cast(uint)(标识符偏移 + 标识符.length + 1);
    const uint 目录长度 = cast(uint)(哈希偏移 + 页数 * 32);
    const uint 总长 = 20 + 目录长度;

    字节缓冲 目录;
    目录.写u32大端(0xFADE0C02); // CodeDirectory
    目录.写u32大端(目录长度);
    目录.写u32大端(0x20400);
    目录.写u32大端(0x2); // ad-hoc
    目录.写u32大端(哈希偏移);
    目录.写u32大端(标识符偏移);
    目录.写u32大端(0);
    目录.写u32大端(cast(uint)页数);
    目录.写u32大端(代码限制 <= uint.max ? cast(uint)代码限制 : 0);
    目录.写u8(32);
    目录.写u8(2); // SHA-256
    目录.写u8(0);
    目录.写u8(cast(ubyte)页指数);
    目录.写u32大端(0);
    目录.写u32大端(0);
    目录.写u32大端(0);
    目录.写u32大端(0);
    目录.写u64大端(代码限制);
    目录.写u64大端(0);
    目录.写u64大端(0);
    目录.写u64大端(0);
    foreach (字符; 标识符)
        目录.写u8(cast(ubyte)字符);
    目录.写u8(0);
    if (目录.数据.length != 哈希偏移)
        throw new Exception("Mach-O 签名：CodeDirectory 头长度错误。");

    foreach (i; 0 .. 页数)
    {
        const ulong 起点 = i * 页大小;
        ulong 长度 = 代码限制 - 起点;
        if (长度 > 页大小)
            长度 = 页大小;
        const 摘要 = 计算SHA256(文件前缀[cast(size_t)起点 .. cast(size_t)(起点 + 长度)]);
        foreach (值; 摘要)
            目录.写u8(值);
    }
    if (目录.数据.length != 目录长度)
        throw new Exception("Mach-O 签名：CodeDirectory 长度错误。");

    字节缓冲 块;
    块.写u32大端(0xFADE0CC0); // SuperBlob
    块.写u32大端(总长);
    块.写u32大端(1);
    块.写u32大端(0); // CSSLOT_CODEDIRECTORY
    块.写u32大端(20);
    块.追加(目录.数据);
    if (块.数据.length != 总长)
        throw new Exception("Mach-O 签名：SuperBlob 长度错误。");
    return 块.数据;
}
