//! macOS dylib and bundle finalization: an object a wrapper links into
//! every macOS shared link (`-dynamiclib`, `-bundle`), as dso_fini.zig is
//! linux's.
//!
//! zig's Mach-O linker (0.17.1) gives ___dso_handle an address in
//! __DATA,__data, where Apple's linker gives the image's start. clang
//! registers a C destructor (`__attribute__((destructor))`, which Darwin
//! turns into an atexit registration) and a C++ static's destructor as
//! `__cxa_atexit(f, arg, &__dso_handle)`, and when an image is closed
//! libSystem runs the handlers whose handle lies in the image's text
//! only: the handler stays registered, and exit() later calls code that
//! is gone ("caught segfault ... invalid permissions" at R's end after
//! library(XML); unloadNamespace("XML"): zig-libxml2 has such a
//! destructor, and XML really closes its library; r-zig-pixi's just-works
//! lane, macOS 26.4 and 27.2, arm64). C++ libraries were spared only
//! because zig's libc++ has thread-local variables, which keep the image
//! loaded.
//!
//! This hidden `__cxa_atexit` binds every call in the image (archives
//! compiled earlier too) and passes an address in the image's own text
//! to libSystem's, found by dlsym, so the handler runs at dlclose as with
//! Apple's linker. An own `___dso_handle` is refused ("duplicate symbol
//! definition: defined by internal"). Nothing is exported. atexit() is
//! not touched.
const Handler = *const fn (?*anyopaque) callconv(.c) void;
const Atexit = *const fn (Handler, ?*anyopaque, ?*const anyopaque) callconv(.c) c_int;
extern "c" fn dlsym(handle: ?*anyopaque, name: [*:0]const u8) ?*anyopaque;

fn cxaAtexit(f: Handler, arg: ?*anyopaque, _: ?*const anyopaque) callconv(.c) c_int {
    // RTLD_DEFAULT on macOS is (void *)-2
    const rtld_default: ?*anyopaque = @ptrFromInt(@as(usize, @bitCast(@as(isize, -2))));
    const real: Atexit = @ptrCast(@alignCast(dlsym(rtld_default, "__cxa_atexit") orelse return -1));
    return real(f, arg, @ptrCast(&cxaAtexit));
}

comptime {
    @export(&cxaAtexit, .{ .name = "__cxa_atexit", .visibility = .hidden });
}
