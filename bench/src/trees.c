#include <stdio.h>
#include <stdlib.h>
typedef struct T{struct T*l,*r;}T;
static T*make(int d){T*t=malloc(sizeof*t); if(d==0){t->l=t->r=0;}else{t->l=make(d-1);t->r=make(d-1);} return t;}
static long long check(T*t){return t->l?1+check(t->l)+check(t->r):1;}
static void del(T*t){if(t->l){del(t->l);del(t->r);}free(t);}
int main(void){int n=18;T*s=make(n+1);printf("stretch %lld\n",check(s));del(s);T*lng=make(n);for(int d=4;d<=n;d+=4){int it=1<<(n-d+4);long long c=0;for(int i=0;i<it;i++){T*t=make(d);c+=check(t);del(t);}printf("%d %d %lld\n",it,d,c);}printf("long %lld\n",check(lng));}
