//! Rule group M-23: C++ modules off in C++ compiles for macOS targets,
//! from r-zig-pixi (its just-works lane, 2027-01-01).
//!
//! Apple's SDK 27 (MacOSX27.sdk and MacOSX27.2.sdk, command line tools
//! 27.x) changed usr/include/math.h: when `__has_feature(modules)`, which
//! clang turns on for C++20 and later, math.h defines
//! `__need_infinity_nan` and includes <float.h> for INFINITY and NAN
//! alone. In a C++ compile that include reaches libc++'s float.h first,
//! which sets its include guard `_LIBCPP_FLOAT_H` and passes the partial
//! request on to clang's float.h (which defines only INFINITY and NAN
//! for it); every later <float.h> or <cfloat> then adds nothing, and
//! DBL_MAX, FLT_MAX and the rest stay undefined ("use of undeclared
//! identifier 'DBL_MAX'"). zig 0.17.1's libc++ (clang 22.1.8) works this
//! way; Apple's clang with Apple's libc++ does not fail. Apple's SDKs 13.3
//! to 26.5 have no such lines, but zig 0.17.1's own macOS headers
//! (lib/libc/include/any-darwin-any/math.h) do, so a macOS compile with
//! no SDK (a cross compile) fails the same way (libs-zig-pixi, with
//! -D__need_float_float= as its own cure since its slice7). LLVM removed
//! libc++'s float.h wrapper after LLVM 22 (llvm-project 501645cbebf7):
//! the rule can go once zig ships that libc++. On a macOS 27.2.1 host, of 225 CRAN packages
//! built from source with -std=gnu++20 (R's default), lobstr, nanoarrow
//! and rgl failed, and seven that depend on them (arrow, purrr, tidyr,
//! ...).
//!
//! The rule: a C++ compile for a macOS target gets `-fno-cxx-modules`,
//! which makes `__has_feature(modules)` false, as it is before C++20.
//! With it the ten packages installed and loaded (same host and env; the
//! control without it failed as before). It turns off C++ modules only,
//! which no R package was seen to use, not the rest of C++20.
//!
//! - A C++ compile: the `cxx` tool, or `cc` with a `-x` word that names
//!   C++ or Objective-C++ (`-x c++`, `-xc++`, `-x objective-c++`, their
//!   -header forms), or an input with a C++ suffix (.cc, .cp, .cxx,
//!   .cpp, .CPP, .c++, .C, .ii, .mm, .M, .mii); and it compiles: a -c,
//!   -S, -E, -M, -MM or -fsyntax-only word, or a source input (a compile
//!   and a link in one command, as a configure test is). Not a link of
//!   objects alone, where clang would call the flag unused, and not a
//!   query (-dumpversion, -v, -### with no input).
//! - The caller's choice wins: no flag when a word is -fcxx-modules,
//!   -fno-cxx-modules, -fmodules or -fno-modules.
//! - The flag goes at the end of the words.
const std = @import("std");
const mem = std.mem;
const Allocator = mem.Allocator;
const link_rules = @import("link_rules.zig");

pub const flag = "-fno-cxx-modules";

const cxx_suffixes = [_][]const u8{ ".cc", ".cp", ".cxx", ".cpp", ".CPP", ".c++", ".C", ".ii", ".mm", ".M", ".mii" };
const c_suffixes = [_][]const u8{ ".c", ".i", ".m" };

/// `words` given to `tool` for `target`, with the flag when the rule
/// applies; `words` itself otherwise.
pub fn rewrite(a: Allocator, cxx_tool: bool, target: []const u8, words: []const []const u8) Allocator.Error![]const []const u8 {
    if (!wanted(cxx_tool, target, words)) return words;
    return mem.concat(a, []const u8, &.{ words, &.{flag} });
}

/// Whether the rule applies (the file's header).
pub fn wanted(cxx_tool: bool, target: []const u8, words: []const []const u8) bool {
    if (link_rules.osOf(target) != .macos) return false;
    for (words) |w| for ([_][]const u8{ "-fcxx-modules", "-fno-cxx-modules", "-fmodules", "-fno-modules" }) |f| {
        if (mem.eql(u8, w, f)) return false;
    };
    if (!(cxx_tool or namesCxx(words))) return false;
    return compiles(words);
}

/// A `-x` word for C++ or Objective-C++, or an input with a C++ suffix.
pub fn namesCxx(words: []const []const u8) bool {
    for (words, 0..) |w, i| {
        const lang: ?[]const u8 = if (mem.eql(u8, w, "-x"))
            (if (i + 1 < words.len) words[i + 1] else null)
        else if (mem.startsWith(u8, w, "-x") and w.len > 2) w[2..] else null;
        if (lang) |l| if (mem.startsWith(u8, l, "c++") or mem.startsWith(u8, l, "objective-c++")) return true;
        if (isInput(words, i) and hasSuffix(w, &cxx_suffixes)) return true;
    }
    return false;
}

/// A mode word that compiles without linking, or a source input.
pub fn compiles(words: []const []const u8) bool {
    for (words, 0..) |w, i| {
        for ([_][]const u8{ "-c", "-S", "-E", "-M", "-MM", "-fsyntax-only" }) |f| if (mem.eql(u8, w, f)) return true;
        if (isInput(words, i) and (hasSuffix(w, &cxx_suffixes) or hasSuffix(w, &c_suffixes))) return true;
    }
    return false;
}

/// Word `i` is an input: not an option and not an option's value (the
/// words after -o, -x, -MF, -MT, -MQ, -include, -isystem, -I, -D, -U
/// given apart).
fn isInput(words: []const []const u8, i: usize) bool {
    const w = words[i];
    if (w.len == 0 or w[0] == '-') return false;
    if (i > 0) for ([_][]const u8{ "-o", "-x", "-MF", "-MT", "-MQ", "-include", "-isystem", "-idirafter", "-iquote", "-I", "-D", "-U", "-arch", "-target" }) |f| {
        if (mem.eql(u8, words[i - 1], f)) return false;
    };
    return true;
}

fn hasSuffix(w: []const u8, suffixes: []const []const u8) bool {
    for (suffixes) |s| if (mem.endsWith(u8, w, s)) return true;
    return false;
}

// ---------------------------------------------------------------------------

const testing = std.testing;

fn expectWords(expected: []const []const u8, actual: []const []const u8) !void {
    try testing.expectEqual(expected.len, actual.len);
    for (expected, actual) |e, x| try testing.expectEqualStrings(e, x);
}

test "a C++ compile for macOS gets the flag at the end; linux, Windows and C do not" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const compile = [_][]const u8{ "-std=gnu++20", "-I/r/include", "-c", "a.cpp", "-o", "a.o" };
    for ([_][]const u8{ "aarch64-macos-none", "x86_64-macos.13.0-none" }) |t|
        try expectWords(&(compile ++ [_][]const u8{flag}), try rewrite(a, true, t, &compile));
    for ([_][]const u8{ "x86_64-linux-gnu", "aarch64-windows-gnu", "wasm32-emscripten" }) |t|
        try expectWords(&compile, try rewrite(a, true, t, &compile));
    const c = [_][]const u8{ "-std=gnu2x", "-c", "a.c", "-o", "a.o" };
    try expectWords(&c, try rewrite(a, false, "aarch64-macos-none", &c));
}

test "cc names C++ by -x or by suffix; a link of objects and a query get nothing" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const m = "aarch64-macos-none";
    try testing.expect(wanted(false, m, &.{ "-x", "c++", "-c", "-", "-o", "a.o" }));
    try testing.expect(wanted(false, m, &.{ "-xobjective-c++", "-E", "a.h" }));
    try testing.expect(wanted(false, m, &.{ "-c", "rcpp.cc" }));
    try testing.expect(wanted(false, m, &.{ "-c", "a.mm" }));
    try testing.expect(wanted(true, m, &.{ "conftest.cpp", "-o", "conftest" }));
    try testing.expect(wanted(true, m, &.{ "-fsyntax-only", "x.cpp" }));
    try testing.expect(!wanted(true, m, &.{ "-dynamiclib", "-o", "p.so", "a.o", "-L/r/lib", "-lR" }));
    try testing.expect(!wanted(true, m, &.{"-dumpversion"}));
    try testing.expect(!wanted(true, m, &.{ "-v", "-###" }));
    // an output or an -include named like a source is no input
    try testing.expect(!wanted(true, m, &.{ "-o", "a.cpp", "a.o" }));
    try testing.expect(!wanted(false, m, &.{ "-c", "a.c", "-include", "b.hpp" }));
    // the caller's choice
    for ([_][]const u8{ "-fcxx-modules", "-fno-cxx-modules", "-fmodules", "-fno-modules" }) |f|
        try testing.expect(!wanted(true, m, &.{ f, "-c", "a.cpp" }));
    const words = [_][]const u8{ "-c", "a.cpp" };
    const same: []const []const u8 = &words;
    try testing.expectEqual(same.ptr, (try rewrite(a, true, "x86_64-linux-gnu", &words)).ptr);
}
