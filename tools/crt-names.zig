//! crt-names IN OUT: compiler_rt.zig with rule group M-26
//! (src/crt_names.zig) applied, for a build that compiles zig's
//! compiler_rt again (r-zig-pixi's rzig build; `zig build` here).
const std = @import("std");
const ztc = @import("zig_toolchain_core");

pub fn main(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 3) {
        std.log.err("usage: crt-names IN OUT", .{});
        return 2;
    }
    const io = init.io;
    const cwd = std.Io.Dir.cwd();
    const src = try cwd.readFileAlloc(io, args[1], a, .limited(16 * 1024 * 1024));
    const out = ztc.crt_names.rewrite(a, src) catch |e| {
        std.log.err("{s}: {t} (not zig 0.17's compiler_rt.zig?)", .{ args[1], e });
        return 1;
    };
    try cwd.writeFile(io, .{ .sub_path = args[2], .data = out });
    return 0;
}
