module 测试.公共.断言;

import core.sync.mutex : Mutex;
import std.stdio : writeln;

__gshared int 通过;
__gshared int 失败;
private __gshared Mutex 计数锁;

shared static this()
{
    计数锁 = new Mutex;
}

void 断言(bool 条件, string 说明)
{
    synchronized (计数锁)
    {
        if (条件)
        {
            ++通过;
        }
        else
        {
            ++失败;
            writeln("失败：", 说明);
        }
    }
}
