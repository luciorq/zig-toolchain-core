//! The module's entry point, the function every row of the shared test
//! table tests (tests/table/README.md): the shared rules, applied to the
//! words a build gives a compiler driver or linker, before any project
//! defaults (`-target`, `-mcpu=baseline`, project flags).
//!
//! Each rule group is its own file under src/ and one step here, in a
//! fixed order. The groups so far:
//!
//! - linker_args.zig (register M-2): linker options zig cc cannot take,
//!   out of -Wl, and -Xlinker; for `cc` and `cxx`, on every target.
const std = @import("std");
const Allocator = std.mem.Allocator;
const linker_args = @import("linker_args.zig");

/// The program the words were given to.
pub const Tool = enum {
    /// `zig cc`
    cc,
    /// `zig c++`
    cxx,
    /// the linker itself (`zig ld.lld`, `zig ld64.lld`, `zig lld-link`)
    ld,
};

/// The environment the rules read, as name and value pairs; a name that
/// is not in it is unset.
pub const Env = []const [2][]const u8;

/// `name`'s value in `env`, or null when it is unset. The last pair for
/// a name wins.
pub fn getEnv(env: Env, name: []const u8) ?[]const u8 {
    var i = env.len;
    while (i > 0) {
        i -= 1;
        if (std.mem.eql(u8, env[i][0], name)) return env[i][1];
    }
    return null;
}

/// What the caller knows about the command that its words do not say:
/// facts that take reading files, which `rewrite` does not do. A field
/// the caller leaves at its default is unknown, and no rule guesses it.
pub const Facts = struct {
    /// Whether an input object of the link has debug info. null: the
    /// caller did not look. `debug_info.anyInput` computes it.
    debug_inputs: ?bool = null,
};

/// The command for zig: its words, and the environment variables to set
/// for it, as name and value pairs. A name in `env` gets its new value;
/// every other variable stays as the caller has it.
pub const Out = struct {
    words: []const []const u8,
    env: Env = &.{},
};

/// What `rewrite` gives back: the command for zig, or the reason it
/// refuses the words.
pub const Result = union(enum) {
    out: Out,
    /// the error message, for the build's log
    fail: []const u8,
};

/// The words `in`, given to `tool` for `target` (a zig target triple),
/// with every shared rule applied. `env` is the caller's environment, as
/// zig would see it; `facts` what the caller knows besides. `allocator`
/// is best an arena: the result is allocated in it and nothing is freed;
/// words that do not change are `in`'s own.
pub fn rewrite(
    allocator: Allocator,
    tool: Tool,
    target: []const u8,
    env: Env,
    facts: Facts,
    in: []const []const u8,
) Allocator.Error!Result {
    // no rule reads them yet
    _ = target;
    _ = env;
    _ = facts;
    var words = in;
    switch (tool) {
        .cc, .cxx => words = try linker_args.rewrite(allocator, words),
        // linker words come without -Wl, and -Xlinker: no rule yet
        .ld => {},
    }
    return .{ .out = .{ .words = words } };
}

test "linker words are rewritten for cc and c++, not for the linker" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const in: []const []const u8 = &.{ "-Wl,-lm", "a.o" };
    for ([_]Tool{ .cc, .cxx }) |t| {
        const r = try rewrite(a, t, "x86_64-linux-gnu", &.{}, .{}, in);
        try std.testing.expectEqual(@as(usize, 2), r.out.words.len);
        try std.testing.expectEqualStrings("-lm", r.out.words[0]);
        try std.testing.expectEqual(@as(usize, 0), r.out.env.len);
    }
    const r = try rewrite(a, .ld, "x86_64-linux-gnu", &.{}, .{}, in);
    try std.testing.expectEqual(in.ptr, r.out.words.ptr);
}

test getEnv {
    const env: Env = &.{ .{ "A", "1" }, .{ "B", "2" }, .{ "A", "3" } };
    try std.testing.expectEqualStrings("3", getEnv(env, "A").?);
    try std.testing.expectEqualStrings("2", getEnv(env, "B").?);
    try std.testing.expectEqual(null, getEnv(env, "C"));
}
