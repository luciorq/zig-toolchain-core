//! Rule group M-27: `-include signal.h` in C++ compiles for Windows
//! targets.
//!
//! With Rtools' gcc, <mutex> and <thread> (libstdc++) include mingw's
//! pthread.h, which includes signal.h, so C++ code that uses SIGINT
//! compiles without naming <csignal>. zig's libc++ brings no pthread.h
//! there: <mutex> + <thread> + <string> and then SIGINT is "undeclared
//! identifier 'SIGINT'" on x86_64 and aarch64 Windows (r-zig-pixi's
//! just-works lane, F145: CRAN's reticulate 1.48.0, which umap and
//! ICESat2VegR need, stops on win-64 and installs and loads with the
//! include; a three-line file fails on both arches without it).
//!
//! The rule: a C++ compile (`cxx`, or `cc` with a C++ `-x` or input, as
//! cxx_modules.zig reads them) for a Windows target gets `-include
//! signal.h` at the end of its words, as the headers of Rtools give it.
//! Not for C (windres preprocesses .rc files with `-E -xc`), links,
//! queries, `-nostdinc` or `-ffreestanding` compiles, or other OSes.
const std = @import("std");
const mem = std.mem;
const Allocator = mem.Allocator;
const link_rules = @import("link_rules.zig");
const cxx_modules = @import("cxx_modules.zig");

pub const words_added = [_][]const u8{ "-include", "signal.h" };

/// `words` given to `tool` for `target`, with the include when the rule
/// applies; `words` itself otherwise.
pub fn rewrite(a: Allocator, cxx_tool: bool, target: []const u8, words: []const []const u8) Allocator.Error![]const []const u8 {
    if (!wanted(cxx_tool, target, words)) return words;
    return mem.concat(a, []const u8, &.{ words, &words_added });
}

/// Whether the rule applies (the file's header).
pub fn wanted(cxx_tool: bool, target: []const u8, words: []const []const u8) bool {
    if (link_rules.osOf(target) != .windows) return false;
    for (words, 0..) |w, i| {
        if (mem.eql(u8, w, "-nostdinc") or mem.eql(u8, w, "-ffreestanding")) return false;
        // an explicit C language, even from zig c++
        const lang: ?[]const u8 = if (mem.eql(u8, w, "-x")) (if (i + 1 < words.len) words[i + 1] else null) else if (mem.startsWith(u8, w, "-x") and w.len > 2) w[2..] else null;
        if (lang) |l| if (mem.eql(u8, l, "c") or mem.eql(u8, l, "c-header") or mem.eql(u8, l, "assembler-with-cpp") or mem.eql(u8, l, "assembler")) return false;
    }
    if (!(cxx_tool or cxx_modules.namesCxx(words))) return false;
    return cxx_modules.compiles(words);
}

// ---------------------------------------------------------------------------

const testing = std.testing;

fn expectWords(expected: []const []const u8, actual: []const []const u8) !void {
    try testing.expectEqual(expected.len, actual.len);
    for (expected, actual) |e, x| try testing.expectEqualStrings(e, x);
}

test "a Windows C++ compile gets -include signal.h; C, links, other OSes nothing" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const w = "x86_64-windows-gnu";
    try expectWords(&.{ "-O2", "-c", "a.cpp", "-o", "a.o", "-include", "signal.h" }, try rewrite(a, true, w, &.{ "-O2", "-c", "a.cpp", "-o", "a.o" }));
    try expectWords(&.{ "-c", "a.cc", "-include", "signal.h" }, try rewrite(a, false, "aarch64-windows-gnu", &.{ "-c", "a.cc" }));
    try expectWords(&.{ "-x", "c++", "-c", "a.x", "-include", "signal.h" }, try rewrite(a, false, w, &.{ "-x", "c++", "-c", "a.x" }));
    for ([_]struct { bool, []const u8, []const []const u8 }{
        .{ false, w, &.{ "-c", "a.c" } },
        .{ false, w, &.{ "-E", "-xc", "-DRC_INVOKED", "r.rc" } },
        .{ true, w, &.{ "-x", "c", "-c", "a.c" } },
        .{ true, w, &.{ "-shared", "-o", "p.dll", "a.o" } },
        .{ true, w, &.{"--version"} },
        .{ true, w, &.{ "-nostdinc", "-c", "a.cpp" } },
        .{ true, "x86_64-linux-gnu", &.{ "-c", "a.cpp" } },
        .{ true, "aarch64-macos-none", &.{ "-c", "a.cpp" } },
    }) |c| try testing.expectEqual(c[2].ptr, (try rewrite(a, c[0], c[1], c[2])).ptr);
}
