#include <stdio.h>
#include <stdlib.h>
int main(void){int n=700;double**a=malloc(n*8),**b=malloc(n*8),**c=malloc(n*8);for(int i=0;i<n;i++){a[i]=malloc(n*8);b[i]=malloc(n*8);c[i]=calloc(n,8);for(int j=0;j<n;j++){a[i][j]=i*j%7;b[i][j]=i+j;}}
for(int i=0;i<n;i++)for(int k=0;k<n;k++){double x=a[i][k];for(int j=0;j<n;j++)c[i][j]+=x*b[k][j];}
double s=0;for(int i=0;i<n;i++)s+=c[i][i];printf("%.1f\n",s);}
