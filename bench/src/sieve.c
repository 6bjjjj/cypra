#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
int main(void){long long n=50000000;bool*f=malloc(n+1);memset(f,1,n+1);long long c=0;for(long long i=2;i<=n;i++)if(f[i]){c++;for(long long j=i*i;j<=n;j+=i)f[j]=false;}printf("%lld\n",c);}
