/* exp from the C library (0) or from zig's compiler_rt (1): glibc's
   exp(1) is M_E, compiler_rt's one ulp above. The __int128 division pulls
   compiler_rt in, as it does in R's libR. */
#include <math.h>
volatile double one = 1.0;
volatile __int128 n = 1000, d = 7;
int main(void) {
    __int128 q = n / d;
    return (exp(one) == M_E && q == 142) ? 0 : 1;
}
