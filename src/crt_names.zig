//! Rule group M-26: R's and packages' exp, log, sin, ... from the C
//! library, not from zig's compiler_rt.
//!
//! zig 0.17.1's compiler_rt is one object, and it defines weak exp, log,
//! sin, cos, tan, fma, fmod, ... (compiler_rt.zig's symbol()). Any helper
//! a link needs from it (an __int128 division, __clear_cache, ...) pulls
//! the whole object in, and a definition in an object beats the shared
//! libm's, so the library computes with compiler_rt's functions: about
//! 10% of exp values differ from glibc's in the last bit, exp(1) != M_E,
//! and exp is about 3 times slower (r-zig-pixi's just-works lane F152,
//! two reviews: linux x86_64 and aarch64, macOS arm64, Windows arm64; the
//! same in upstream zig 0.17.1). Packages carry their own copies too.
//!
//! The cure: compiler_rt built again from the zig's own sources with
//! `symbol()` leaving out the names the linked C library has, and linked
//! before zig's, so zig's object is never pulled. Only those names:
//! glibc's and macOS' double, float and long double cos, exp, exp2, fma,
//! fmod, log, log10, log2, sin, tan, and glibc's sincos; ucrt's double and
//! float ones without sincos. f16, f80 and f128 functions, and every name
//! for musl, wasi and other C libraries, whose libm names come from
//! compiler_rt alone, stay. (A wider cure, by the same finders, broke
//! Windows, musl and wasi links, or let exp back in through expf128,
//! which glibc 2.17 lacks.)
//!
//! `rewrite` is that change to compiler_rt.zig's text; tools/crt-names.zig
//! applies it at build time. The rule is compiled into the archive, so it
//! holds only when the archive is built with libc linked (`-lc`): the
//! test reads `builtin.link_libc`.
const std = @import("std");
const mem = std.mem;
const Allocator = mem.Allocator;

/// The line of compiler_rt.zig (zig 0.17.1) that opens symbol().
pub const anchor = "pub inline fn symbol(comptime func: *const anyopaque, comptime name: []const u8) void {\n";

/// The declarations put before symbol().
pub const filter =
    \\// zig-toolchain-core (rule group M-26, src/crt_names.zig): the names the
    \\// linked C library has are left to it
    \\const ztc_libc_has_libm = builtin.link_libc and (builtin.os.tag.isDarwin() or
    \\    (builtin.os.tag == .linux or builtin.os.tag == .windows) and builtin.abi.isGnu());
    \\fn ztcInLibm(comptime name: []const u8) bool {
    \\    if (!ztc_libc_has_libm) return false;
    \\    @setEvalBranchQuota(20000);
    \\    for ([_][]const u8{ "cos", "exp", "exp2", "fma", "fmod", "log", "log10", "log2", "sin", "sincos", "tan" }) |f| {
    \\        if (builtin.os.tag != .linux and std.mem.eql(u8, f, "sincos")) continue;
    \\        for ([_][]const u8{ "", "f", "l" }) |s| {
    \\            if (builtin.os.tag == .windows and std.mem.eql(u8, s, "l")) continue;
    \\            if (std.mem.eql(u8, name, f ++ s)) return true;
    \\        }
    \\    }
    \\    return false;
    \\}
    \\
    \\
;

/// The line put first in symbol()'s body.
pub const guard = "    if (comptime ztcInLibm(name)) return;\n";

pub const Error = error{ NoAnchor, TwoAnchors, AlreadyRewritten } || Allocator.Error;

/// compiler_rt.zig's text with the rule: `filter` before symbol(),
/// `guard` first in its body. An error when symbol()'s line is not there
/// once (another zig's compiler_rt), or the text has the rule already.
pub fn rewrite(a: Allocator, src: []const u8) Error![]u8 {
    if (mem.indexOf(u8, src, "ztcInLibm") != null) return error.AlreadyRewritten;
    const at = mem.indexOf(u8, src, anchor) orelse return error.NoAnchor;
    if (mem.indexOfPos(u8, src, at + anchor.len, anchor) != null) return error.TwoAnchors;
    return mem.concat(a, u8, &.{ src[0..at], filter, anchor, guard, src[at + anchor.len ..] });
}

const testing = std.testing;

test rewrite {
    const src = "const builtin = @import(\"builtin\");\nconst std = @import(\"std\");\n\n" ++ anchor ++
        "    @export(func, .{ .name = name });\n}\n";
    const out = try rewrite(testing.allocator, src);
    defer testing.allocator.free(out);
    try testing.expect(mem.indexOf(u8, out, filter ++ anchor ++ guard ++ "    @export(func") != null);
    try testing.expect(mem.startsWith(u8, out, "const builtin = @import(\"builtin\");\n"));
    try testing.expectError(error.AlreadyRewritten, rewrite(testing.allocator, out));
    try testing.expectError(error.NoAnchor, rewrite(testing.allocator, "const x = 1;\n"));
    try testing.expectError(error.TwoAnchors, rewrite(testing.allocator, anchor ++ "}\n" ++ anchor ++ "}\n"));
}
