#include <stdio.h>
#include <stdlib.h>
typedef struct { long long k; double v; } P;
static int cd(const void*a,const void*b){double x=*(double*)a,y=*(double*)b;return (x>y)-(x<y);}
static int cp(const void*a,const void*b){const P*x=a,*y=b; if(x->k!=y->k) return x->k<y->k?-1:1; return (x->v<y->v)-(x->v>y->v);}
int main(void){long long s=7;int n=5000000;double*x=malloc(n*8),*y=malloc(n*8);for(int i=0;i<n;i++){s=(s*1103515245+12345)%2147483648LL;x[i]=y[i]=s/2147483648.0;}qsort(y,n,8,cd);P*p=malloc(1000000*sizeof*p);for(int i=0;i<1000000;i++)p[i]=(P){(long long)(x[i]*1000),x[i]};qsort(p,1000000,sizeof*p,cp);printf("%.9f %.9f %.9f %.9f\n",y[0],y[2500000],p[10].v,p[999999].v);}
