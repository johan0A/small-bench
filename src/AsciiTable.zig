const std = @import("std");
const Table = @This();

pub const Color = std.Io.tty.Color;

pub const ColumnOptions = struct {
    name: []const u8,
    color: Color = .white,
};

pub const Column = struct {
    width: usize,
};

arena: std.heap.ArenaAllocator,
columns_options: []const ColumnOptions,
columns: []Column,
cells: std.ArrayList([]const u8),

pub fn init(gpa: std.mem.Allocator, columns_options: []const ColumnOptions) !Table {
    var arena = std.heap.ArenaAllocator.init(gpa);
    const columns = try arena.allocator().alloc(Column, columns_options.len);
    for (columns_options, columns) |options, *column| {
        column.* = .{ .width = options.name.len };
    }

    return .{
        .arena = arena,
        .columns_options = columns_options,
        .columns = columns,
        .cells = .empty,
    };
}

pub fn deinit(self: *Table) void {
    self.arena.deinit();
}

pub fn addCellFailable(self: *Table, comptime fmt: []const u8, args: anytype) !void {
    const cell_str = try std.fmt.allocPrint(self.arena.allocator(), fmt, args);

    try self.cells.append(self.arena.allocator(), cell_str);
}

pub fn addCell(self: *Table, comptime fmt: []const u8, args: anytype) void {
    self.addCellFailable(fmt, args) catch @panic("");
}

pub fn print(self: *Table) void {
    var buffer: [64]u8 = undefined;
    const bw = std.Progress.lockStderrWriter(&buffer);
    defer std.Progress.unlockStderrWriter();
    self.printEx(bw, .detect(std.fs.File.stderr())) catch {};
    bw.writeByte('\n') catch {};
}

pub fn printEx(self: *Table, writer: *std.Io.Writer, tty: std.Io.tty.Config) !void {
    const column_separation_width = 3;

    for (self.cells.items, 0..) |cell, i| {
        const column_index = i % self.columns.len;
        const column = &self.columns[column_index];
        column.width = @max(column.width, cell.len);
    }

    try tty.setColor(writer, .dim);
    const row_count = (self.cells.items.len + self.columns.len - 1) / self.columns.len;
    const number_column_width = if (row_count == 0) 1 else std.fmt.count("{}", .{row_count - 1});

    try writer.writeAll(" #");
    try writer.splatByteAll(' ', number_column_width - 1);

    for (self.columns_options, 0..) |col, i| {
        try writer.splatByteAll(' ', column_separation_width);
        const padding = self.columns[i].width - col.name.len;
        try writer.splatByteAll(' ', padding / 2);
        try writer.print("{s}", .{col.name});
        try writer.splatByteAll(' ', padding - padding / 2);
    }

    try tty.setColor(writer, .reset);

    for (self.cells.items, 0..) |cell, i| {
        const column_index = i % self.columns.len;
        const row_idx = i / self.columns.len;

        if (column_index == 0) {
            try writer.writeByte('\n');
            try tty.setColor(writer, .dim);
            try writer.print(" {}", .{row_idx});
            const num_width = std.fmt.count("{}", .{row_idx});
            try writer.splatByteAll(' ', number_column_width - num_width);
            try tty.setColor(writer, .reset);
        }

        const options = self.columns_options[column_index];
        const column = self.columns[column_index];

        try writer.splatByteAll(' ', column_separation_width);

        try tty.setColor(writer, options.color);
        try writer.writeAll(cell);
        try tty.setColor(writer, .reset);
        try writer.splatByteAll(' ', column.width - cell.len);
    }
}

pub fn main() !void {
    var gpa_impl = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa_impl.deinit();
    const gpa = gpa_impl.allocator();

    var table: Table = try .init(gpa, &.{
        .{ .name = "name", .color = .cyan },
        .{ .name = "type", .color = .yellow },
        .{ .name = "size" },
        .{ .name = "modified" },
    });
    defer table.deinit();

    // try table.addRows(gpa, &.{
    //     .{ ".zig-cache", "dir", "12 B", "5 hours ago" },
    //     .{ "build.zig", "file", "786 B", "5 hours ago" },
    //     .{ "build.zig.zon", "file", "234 B", "5 hours ago" },
    //     .{ "src", "dir", "162 B", "3 hours ago" },
    // });

    for ([_][]const []const u8{
        &.{ ".zig-cache", "dir", "12 B", "5 hours ago" },
        &.{ "build.zig", "file", "786 B", "5 hours ago" },
        &.{ "build.zig.zon", "file", "234 B", "5 hours ago" },
        &.{ "src", "dir", "162 B", "3 hours ago" },
    }) |row| {
        for (row) |cell| {
            table.addCell("{s}", .{cell});
        }
    }

    table.print();

    var stats: Table = try .init(gpa, &.{
        .{ .name = "metric" },
        .{ .name = "value", .color = .green },
        .{ .name = "unit" },
    });
    defer stats.deinit();

    stats.addCell("CPU Usage", .{});
    stats.addCell("{d:.2}", .{45.23});
    stats.addCell("%", .{});
    stats.addCell("Memory", .{});
    stats.addCell("{d:.2}", .{1024.56});
    stats.addCell("MB", .{});
    stats.addCell("Temperature", .{});
    stats.addCell("{d:.2}", .{72.1});
    stats.addCell("°C", .{});

    stats.print();
}
