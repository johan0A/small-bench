const std = @import("std");
const builtin = @import("builtin");

/// NOTE: on windows currently the count reported is wrong by up to a factor of 16 in my testing.
/// Reason is it actually counts the number of pages mapped due to pagefaults instead of pagefaults
/// in other words pages that were speculatively pre-mapped by the kernel are counted as pagefaults
/// I dont see any way prevent this.
pub fn getPageFaultCount() !u64 {
    switch (builtin.os.tag) {
        .linux, .emscripten, .macos, .ios, .tvos, .watchos, .visionos, .solaris, .illumos => {
            const usage = std.posix.getrusage(std.posix.rusage.SELF);
            return @as(u64, @intCast(usage.majflt)) + @as(u64, @intCast(usage.minflt));
        },
        .windows => {
            const pmc = try std.os.windows.GetProcessMemoryInfo(std.os.windows.GetCurrentProcess());
            return pmc.PageFaultCount;
        },
        else => |tag| @compileError("platform not supported: " ++ @tagName(tag)),
    }
}

pub fn main() !void {
    const size = 4096 * 1024 * 4;
    const allocator = std.heap.page_allocator;

    const initial_count = try getPageFaultCount();

    const buffer = try allocator.alloc(u8, size);
    defer allocator.free(buffer);

    var i: usize = 0;
    while (i < size) : (i += 4096) {
        buffer[i] = 1;
    }

    const final_count = try getPageFaultCount();

    std.debug.print(
        \\Initial page fault count: {d}
        \\Final page fault count: {d}
        \\Page faults caused: {d}
    , .{ initial_count, final_count, final_count - initial_count });
}
