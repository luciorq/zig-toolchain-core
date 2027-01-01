//! Rule group M-25: a macOS bundle link is a dylib link, for `zig cc` and
//! `zig c++`, on macOS targets.
//!
//! zig 0.17.1 does not know `-bundle` (MH_BUNDLE, what dlopen loads as a
//! plugin): `zig cc -bundle a.c` says "argument unused: -bundle" and
//! links an executable ("undefined symbol: _main"), and with
//! `-Wl,-undefined,dynamic_lookup` zig's Mach-O linker aborts ("panic:
//! attempt to use null value"). `-dynamiclib` works, and dlopen loads an
//! MH_DYLIB as it loads a bundle. CMake's MODULE libraries link with
//! -bundle on macOS (CRAN's rswipl; Rduckhts' htslib plugin
//! hfile_libcurl.bundle; r-zig-pixi's just-works lane, F138).
//!
//! The rule: on a link (no compile-only word) for a macOS target,
//! `-bundle` becomes `-dynamiclib`, and `-bundle_loader <executable>`
//! (the program whose symbols a bundle may use, which a dylib link does
//! not take) is dropped; `-undefined dynamic_lookup` already does that
//! part. A word that is another option's value is neither tested nor
//! changed (lib_words.zig's `takes_value`). After compile_words.
const std = @import("std");
const mem = std.mem;
const Allocator = mem.Allocator;
const lib_words = @import("lib_words.zig");
const link_rules = @import("link_rules.zig");
const compile_words = @import("compile_words.zig");

/// `args` with the rule above applied; `args` itself when nothing changes.
pub fn rewrite(a: Allocator, target: []const u8, args: []const []const u8) Allocator.Error![]const []const u8 {
    if (link_rules.osOf(target) != .macos or compile_words.compileOnly(args)) return args;
    var out: std.ArrayList([]const u8) = .empty;
    var changed = false;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const x = args[i];
        // (before takes_value, which has -bundle_loader)
        if (mem.eql(u8, x, "-bundle_loader")) {
            changed = true;
            i += 1;
            continue;
        }
        if (lib_words.takes_value.has(x)) {
            try out.append(a, x);
            if (i + 1 < args.len) {
                try out.append(a, args[i + 1]);
                i += 1;
            }
            continue;
        }
        if (mem.eql(u8, x, "-bundle")) {
            try out.append(a, "-dynamiclib");
            changed = true;
        } else try out.append(a, x);
    }
    return if (changed) out.items else args;
}

// ---------------------------------------------------------------------------

const testing = std.testing;

fn expectWords(expected: []const []const u8, actual: []const []const u8) !void {
    try testing.expectEqual(expected.len, actual.len);
    for (expected, actual) |e, x| try testing.expectEqualStrings(e, x);
}

test "a macOS bundle link becomes a dylib link; elsewhere and on compiles nothing" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const m = "aarch64-macos-none";
    try expectWords(&.{ "-dynamiclib", "-Wl,-undefined,dynamic_lookup", "a.o", "-o", "p.so" }, try rewrite(a, m, &.{ "-bundle", "-Wl,-undefined,dynamic_lookup", "a.o", "-o", "p.so" }));
    try expectWords(&.{ "-dynamiclib", "a.o", "-o", "p.so" }, try rewrite(a, "x86_64-macos.13.0-none", &.{ "-bundle", "-bundle_loader", "/usr/bin/swipl", "a.o", "-o", "p.so" }));
    // the caller's slice when nothing changes: linux, a compile, a dylib link
    for ([_]struct { []const u8, []const []const u8 }{
        .{ "x86_64-linux-gnu", &.{ "-bundle", "a.o", "-o", "p.so" } },
        .{ m, &.{ "-bundle", "-c", "a.c" } },
        .{ m, &.{ "-dynamiclib", "a.o", "-o", "p.so" } },
    }) |c| try testing.expectEqual(c[1].ptr, (try rewrite(a, c[0], c[1])).ptr);
    // an option's value: -o -bundle
    try expectWords(&.{ "-o", "-bundle", "a.o" }, try rewrite(a, m, &.{ "-o", "-bundle", "a.o" }));
}
