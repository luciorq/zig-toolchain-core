//! Rule group M-24: a command that only compiles gets no library or
//! linker word, for `zig cc` and `zig c++`, on every target.
//!
//! gcc and clang ignore a library on a command that compiles and does not
//! link ("linker input unused"). zig 0.17.1 does not: when a.c calls
//! zlibVersion(), `zig cc -c a.c -L<dir> -lz -o a.o` puts the objects of
//! libz.a it needs into a.o (linux x86_64: 4,944 bytes, 2,512 without
//! -lz; macOS arm64: 18,329 bytes), and two such objects fail to link
//! ("duplicate symbol: zlibVersion", ld.lld; "duplicate symbol
//! definition: _zError", zig's Mach-O linker); with an MPI library's
//! archive each object was 3 MB and the Mach-O linker ended in a panic.
//! A package's configure
//! that puts `pkg-config --cflags --libs` or `mpicc -show` into its
//! compile flags does that (CRAN's Rhpc, r-zig-pixi's just-works lane,
//! 2027-01-01); with shared libraries nothing was copied, so only static
//! ones (libs-zig-pixi's) show it.
//!
//! The rule: when a word is `-c`, `-S`, `-E`, `-M`, `-MM` or
//! `-fsyntax-only`, these are dropped, as clang leaves them unused:
//! `-l<name>` and `-l <name>`, `-L<dir>` and `-L <dir>`, `-framework
//! <name>`, `-Wl,...`, `-Xlinker <word>`, and input files that are static
//! or shared libraries (`.a`, `.so`, `.so.<n>...`, `.dylib`, `.tbd`). A
//! word that is another option's value is neither tested nor dropped
//! (lib_words.zig's `takes_value`). After mode_words, whose `-E` and `-c`
//! rule comes first.
const std = @import("std");
const mem = std.mem;
const Allocator = mem.Allocator;
const lib_words = @import("lib_words.zig");

/// A command line, without the program's name.
pub const Args = []const []const u8;

/// `args` with the rule above applied; `args` itself when nothing goes.
pub fn rewrite(a: Allocator, args: Args) Allocator.Error!Args {
    if (!compileOnly(args)) return args;
    var out: std.ArrayList([]const u8) = .empty;
    var dropped = false;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const x = args[i];
        // a library or linker option with its value as the next word
        if (mem.eql(u8, x, "-l") or mem.eql(u8, x, "-L") or mem.eql(u8, x, "-framework") or mem.eql(u8, x, "-Xlinker")) {
            dropped = true;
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
        if ((mem.startsWith(u8, x, "-l") and x.len > 2) or (mem.startsWith(u8, x, "-L") and x.len > 2) or
            mem.startsWith(u8, x, "-Wl,") or (x.len > 0 and x[0] != '-' and isLibrary(x)))
        {
            dropped = true;
            continue;
        }
        try out.append(a, x);
    }
    return if (dropped) out.items else args;
}

/// A word that makes the command compile without linking.
pub fn compileOnly(args: Args) bool {
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const x = args[i];
        if (lib_words.takes_value.has(x)) {
            i += 1;
            continue;
        }
        for ([_][]const u8{ "-c", "-S", "-E", "-M", "-MM", "-fsyntax-only" }) |f| if (mem.eql(u8, x, f)) return true;
    }
    return false;
}

/// A static or shared library by its name: `.a`, `.so`, `.so.<n>...`,
/// `.dylib`, `.tbd`.
fn isLibrary(x: []const u8) bool {
    for ([_][]const u8{ ".a", ".so", ".dylib", ".tbd" }) |s| if (mem.endsWith(u8, x, s)) return true;
    // libz.so.1, libz.so.1.3.1
    if (mem.lastIndexOf(u8, x, ".so.")) |at| {
        for (x[at + 4 ..]) |ch| if (!(std.ascii.isDigit(ch) or ch == '.')) return false;
        return x.len > at + 4;
    }
    return false;
}

// ---------------------------------------------------------------------------

const testing = std.testing;

fn expectWords(expected: []const []const u8, actual: []const []const u8) !void {
    try testing.expectEqual(expected.len, actual.len);
    for (expected, actual) |e, x| try testing.expectEqualStrings(e, x);
}

test "a compile loses its library and linker words; a link keeps them" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectWords(&.{ "-O2", "-I/z/include", "-c", "a.c", "-o", "a.o" }, try rewrite(a, &.{ "-O2", "-I/z/include", "-L/z/lib", "-lz", "-c", "a.c", "-o", "a.o" }));
    try expectWords(&.{ "-c", "a.c" }, try rewrite(a, &.{ "-c", "a.c", "-L", "/z/lib", "-l", "mpi", "-Wl,-rpath,/z/lib", "-Xlinker", "-s", "-framework", "Accelerate", "/z/lib/libz.a", "libm.so.6", "libc++.dylib", "libSystem.tbd" }));
    for ([_][]const u8{ "-S", "-E", "-M", "-MM", "-fsyntax-only" }) |m|
        try expectWords(&.{ m, "a.c" }, try rewrite(a, &.{ m, "a.c", "-lz" }));
    // a link keeps everything, and the slice is the caller's
    const link = [_][]const u8{ "-shared", "-o", "p.so", "a.o", "-L/z/lib", "-lz", "-Wl,-rpath,/z/lib" };
    const same: []const []const u8 = &link;
    try testing.expectEqual(same.ptr, (try rewrite(a, &link)).ptr);
    // an option's value is no library: -o libx.a, -include lib.h
    try expectWords(&.{ "-c", "a.c", "-o", "libx.a" }, try rewrite(a, &.{ "-c", "a.c", "-o", "libx.a" }));
    try expectWords(&.{ "-c", "a.c", "-MF", "-lz" }, try rewrite(a, &.{ "-c", "a.c", "-MF", "-lz" }));
    // a compile with nothing to drop: the caller's slice
    const plain = [_][]const u8{ "-c", "a.c", "-o", "a.o" };
    const p: []const []const u8 = &plain;
    try testing.expectEqual(p.ptr, (try rewrite(a, &plain)).ptr);
}

test isLibrary {
    for ([_][]const u8{ "libz.a", "libz.so", "libz.so.1", "libz.so.1.3.1", "libc++.dylib", "libSystem.tbd" }) |x| try testing.expect(isLibrary(x));
    for ([_][]const u8{ "a.c", "a.o", "a.so.c", "libz.so.x", "liba.s" }) |x| try testing.expect(!isLibrary(x));
}
