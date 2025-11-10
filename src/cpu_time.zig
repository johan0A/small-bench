pub inline fn rdtsc() u64 {
    var hi: u32 = 0;
    var low: u32 = 0;
    asm volatile (
        \\rdtsc
        : [low] "={eax}" (low),
          [hi] "={edx}" (hi),
    );
    return (@as(u64, hi) << 32) | @as(u64, low);
}

pub fn estimateCPUTimerFreq() u64 {
    var timer = std.time.Timer.start() catch @panic("");

    const tsc_start = rdtsc();

    var time = timer.read();
    while (time < 5e6) {
        time = timer.read();
    }

    const tsc_time = rdtsc() - tsc_start;

    return (tsc_time * @as(comptime_int, 1e9)) / (time);
}

const std = @import("std");
