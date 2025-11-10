pub fn profiler(comptime max_zones: comptime_int, comptime enable: bool) type {
    return struct {
        const Anchor = struct {
            label: []const u8 = &.{},
            tsc_elapsed_exclusive: u64 = 0,
            tsc_elapsed_inclusive: u64 = 0,
            hit_count: u64 = 0,
            processed_byte_count: u64 = 0,
        };

        const Profiler = struct {
            anchors: [max_zones]Anchor = @splat(.{}),
            anchor_count: u32 = 0,
            active_anchor_index: u32 = 0,

            start_tsc: u64 = undefined,
            end_tsc: u64 = undefined,
        };

        const ProfilerDisabled = struct {
            start_tsc: u64 = undefined,
            end_tsc: u64 = undefined,
        };

        pub var data: if (enable) Profiler else ProfilerDisabled = .{};

        const Zone = if (enable) struct {
            label: []const u8,
            old_tsc_elapsed_inclusive: u64,
            start_tsc: u64,
            parent_index: u32,
            anchor_index: u32,

            pub inline fn end(self: Zone) void {
                data.active_anchor_index = self.parent_index;

                const elapsed: u64 = cpu_time.rdtsc() - self.start_tsc;

                const parent = &data.anchors[self.parent_index];
                parent.tsc_elapsed_exclusive -%= elapsed;

                const anchor = &data.anchors[self.anchor_index];
                anchor.tsc_elapsed_exclusive +%= elapsed;
                anchor.tsc_elapsed_inclusive = self.old_tsc_elapsed_inclusive + elapsed;
                anchor.hit_count += 1;
                anchor.label = self.label;
            }
        } else struct {
            pub inline fn end(self: Zone) void {
                _ = self;
            }
        };

        pub inline fn zone(comptime label: []const u8) Zone {
            return zoneOptions(label, 0);
        }

        pub inline fn zoneOptions(comptime label: []const u8, byte_count: u64) Zone {
            if (!enable) return .{};

            const unique_index_namespace = struct {
                var index: u32 = 0;
                comptime {
                    _ = label.ptr;
                }
            };

            if (unique_index_namespace.index == 0) {
                unique_index_namespace.index = data.anchor_count + 1;
                data.anchor_count += 1;
            }

            const anchor_index = unique_index_namespace.index;

            var result: Zone = undefined;

            result.parent_index = data.active_anchor_index;

            result.anchor_index = anchor_index;
            result.label = label;

            const anchor: *Anchor = &data.anchors[anchor_index];
            result.old_tsc_elapsed_inclusive = anchor.tsc_elapsed_inclusive;
            anchor.processed_byte_count += byte_count;

            data.active_anchor_index = anchor_index;
            result.start_tsc = cpu_time.rdtsc();

            return result;
        }

        pub fn beginProfile() void {
            data.start_tsc = cpu_time.rdtsc();
        }

        pub fn endAndPrintProfile() void {
            data.end_tsc = cpu_time.rdtsc();
            const cpu_freq = cpu_time.estimateCPUTimerFreq();
            const total_tsc_elapsed: u64 = data.end_tsc - data.start_tsc;

            std.debug.print("Total time: {d:.3}ms (CPU freq {})\n", .{ 1000 * @as(f64, @floatFromInt(total_tsc_elapsed)) / @as(f64, @floatFromInt(cpu_freq)), cpu_freq });

            if (!enable) return;

            var table = Table.init(std.heap.page_allocator, &.{
                .{ .name = "label" },
                .{ .name = "hit" },
                .{ .name = "elapsed cycles" },
                .{ .name = "percent" },
                .{ .name = "w/ children" },
                .{ .name = "processed bytes" },
            }) catch @panic("");
            defer table.deinit();

            for (1..data.anchor_count + 1) |i| {
                printTimeElapsed(&table, total_tsc_elapsed, cpu_freq, data.anchors[i]);
            }

            table.print();
        }

        fn printTimeElapsed(table: *Table, total_tsc_elapsed: u64, time_frequency: u64, anchor: Anchor) void {
            const percent: f64 = 100 * (@as(f64, @floatFromInt(anchor.tsc_elapsed_exclusive)) / @as(f64, @floatFromInt(total_tsc_elapsed)));

            table.addCell("{s}", .{anchor.label});
            table.addCell("[{}]", .{anchor.hit_count});
            table.addCell("{}", .{anchor.tsc_elapsed_exclusive});
            table.addCell("{d:.3}%", .{percent});
            if (anchor.tsc_elapsed_inclusive != anchor.tsc_elapsed_exclusive) {
                const percent_with_children: f64 = 100 * (@as(f64, @floatFromInt(anchor.tsc_elapsed_inclusive)) / @as(f64, @floatFromInt(total_tsc_elapsed)));
                table.addCell("{d:.3}%", .{percent_with_children});
            } else {
                table.addCell("-", .{});
            }

            const seconds = @as(f64, @floatFromInt(anchor.tsc_elapsed_inclusive)) / @as(f64, @floatFromInt(time_frequency));
            const gb_per_s = (@as(f64, @floatFromInt(anchor.processed_byte_count)) / seconds) / comptime std.math.pow(f64, 1024, 3);

            if (anchor.processed_byte_count > 0) {
                table.addCell("{d:.3}mb at {d:.3}gb/s", .{ @as(f64, @floatFromInt(anchor.processed_byte_count)) / comptime std.math.pow(f64, 1024, 2), gb_per_s });
            } else {
                table.addCell("-", .{});
            }
        }
    };
}

pub fn main() !void {
    profiler_.beginProfile();
    const zone = profiler_.zone(@src().fn_name);
    std.Thread.sleep(1e6);
    {
        const inner_zone = profiler_.zoneOptions("inner", 2e7);
        const inner_zone_rec = profiler_.zone(@src().fn_name);
        std.Thread.sleep(1e6);
        inner_zone_rec.end();
        std.Thread.sleep(1e6);
        defer inner_zone.end();
    }
    std.debug.print("\n", .{});

    zone.end();
    profiler_.endAndPrintProfile();
}

const std = @import("std");
const profiler_ = profiler(100, true);
const cpu_time = @import("cpu_time.zig");
const Table = @import("AsciiTable.zig");
