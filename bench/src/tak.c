#include <stdio.h>
#include <stdint.h>
static int64_t tak(int64_t x,int64_t y,int64_t z){ return y>=x?z:tak(tak(x-1,y,z),tak(y-1,z,x),tak(z-1,x,y)); }
int main(void){ int64_t s=0; for(int n=20;n<31;n++) s+=tak(n,16,8); printf("%lld\n",(long long)s); }
