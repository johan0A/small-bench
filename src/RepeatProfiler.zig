pub const State = enum {
    init,
    running,
};

try_for_times: u32,

tsc_freq: u64,
processed_bytes_per_loop: u64,

state: State = .init,
iterations_left: u64,

pagefaults_start: u64 = 0,
timer_start: u64 = 0,
pagefaults_end: u64 = 0,
timer_end: u64 = 0,

total_iterations: u64 = 0,
min_time_pagefaults: u64 = 0,
min_time: u64 = std.math.maxInt(u64),
max_time_pagefaults: u64 = 0,
max_time: u64 = 0,
avg_time: u64 = 0,
timer_ended: bool = false,

pub const RepetionTesterOptions = struct {
    try_for_times: u32 = 10,
    processed_bytes_per_loop: u64 = 0,
};

pub fn init(options: RepetionTesterOptions) RepeatProfiler {
    return .{
        .try_for_times = options.try_for_times,
        .tsc_freq = cpu_time.estimateCPUTimerFreq(),
        .processed_bytes_per_loop = options.processed_bytes_per_loop,
        .iterations_left = options.try_for_times,
    };
}

pub fn next(self: *RepeatProfiler) bool {
    switch (self.state) {
        .init => {
            self.state = .running;
            self.beginTimer();
            return true;
        },
        .running => {
            self.endTimer();
            self.total_iterations += 1;
            self.iterations_left -= 1;

            const time = self.timer_end - self.timer_start;

            self.timer_end = 0;

            if (time > self.max_time) {
                self.max_time = time;
                self.max_time_pagefaults = self.pagefaults_end - self.pagefaults_start;
            }
            self.avg_time += time;

            if (time < self.min_time) {
                self.min_time = time;
                self.min_time_pagefaults = self.pagefaults_end - self.pagefaults_start;

                self.iterations_left = self.try_for_times;
            }

            var buff: [1024]u8 = undefined;
            var gpa_impl: std.heap.FixedBufferAllocator = .init(&buff);
            var table = Table.init(gpa_impl.allocator(), &.{
                .{ .name = "#" },
                .{ .name = "time in cycles" },
                .{ .name = "time in ms" },
                .{ .name = "throughput" },
                .{ .name = "pagefaults" },
            }) catch @panic("");

            const toF64 = struct {
                fn f(value: anytype) f64 {
                    return std.math.lossyCast(f64, value);
                }
            }.f;

            if (self.total_iterations > 1) for (0..6) |_| std.debug.print("\x1b[2K\x1b[1A", .{});

            table.addCell("avg time", .{});
            table.addCell("{}", .{self.avg_time / self.total_iterations});
            table.addCell("{d:.3} ms", .{toF64(self.avg_time / self.total_iterations) / toF64(self.tsc_freq / 1000)});
            table.addCell("{d:.3} gb/s", .{(toF64(self.processed_bytes_per_loop) / 1e9) / ((toF64(self.avg_time) / toF64(self.total_iterations)) / toF64(self.tsc_freq))});
            table.addCell("-", .{});

            table.addCell("max time", .{});
            table.addCell("{}", .{self.max_time});
            table.addCell("{d:.3} ms", .{toF64(self.max_time) / toF64(self.tsc_freq / 1000)});
            table.addCell("{d:.3} gb/s", .{(toF64(self.processed_bytes_per_loop) / 1e9) / (toF64(self.max_time) / toF64(self.tsc_freq))});
            table.addCell("{}", .{self.max_time_pagefaults});

            table.addCell("min time", .{});
            table.addCell("{}", .{self.min_time});
            table.addCell("{d:.3} ms", .{toF64(self.min_time) / toF64(self.tsc_freq / 1000)});
            table.addCell("{d:.3} gb/s", .{(toF64(self.processed_bytes_per_loop) / 1e9) / (toF64(self.min_time) / toF64(self.tsc_freq))});
            table.addCell("{}", .{self.min_time_pagefaults});

            table.print();

            std.debug.print("iterations done: {}\n", .{self.total_iterations});
            std.debug.print("iterations left: {}\n", .{self.iterations_left});

            if (self.iterations_left == 0) return false;
            self.beginTimer();
            return true;
        },
    }
}

pub fn beginTimer(self: *RepeatProfiler) void {
    self.pagefaults_start = pagefaults.getPageFaultCount() catch @panic("");
    self.timer_start = cpu_time.rdtsc();
    self.timer_ended = false;
}

pub fn endTimer(self: *RepeatProfiler) void {
    const time = cpu_time.rdtsc();
    if (!self.timer_ended) {
        self.timer_end = time;
        self.pagefaults_end = pagefaults.getPageFaultCount() catch @panic("");
        self.timer_ended = true;
    }
}

const std = @import("std");

const RepeatProfiler = @This();
const cpu_time = @import("cpu_time.zig");
const pagefaults = @import("pagefaults.zig");
const Table = @import("AsciiTable.zig");

pub fn main() !void {
    var it = RepeatProfiler.init(.{ .processed_bytes_per_loop = 1e9 });
    var rand = std.Random.DefaultPrng.init(0);
    while (it.next()) {
        std.Thread.sleep(rand.random().intRangeAtMost(u64, 0, 1e9));
    }
}
