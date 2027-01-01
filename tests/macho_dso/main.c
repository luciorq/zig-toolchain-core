/* open the library, close it, end: its destructor must run at dlclose
   (before "closed"), not at exit into an unmapped image */
#include <dlfcn.h>
#include <stdio.h>
#include <unistd.h>
int main(int argc, char **argv) {
    if (argc < 2) return 2;
    void *h = dlopen(argv[1], RTLD_NOW);
    if (!h) { puts(dlerror()); return 2; }
    if (dlclose(h) != 0) return 3;
    write(1, "closed\n", 7);
    return 0;
}
