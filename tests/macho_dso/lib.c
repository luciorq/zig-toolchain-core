#include <unistd.h>
static __attribute__((destructor)) void fini(void) { write(1, "fini ran\n", 9); }
int f(void) { return 1; }
