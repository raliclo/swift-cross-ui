// Check rendered window pixels independently of the app replay log.
// 獨立檢查實際視窗像素，不依賴 app 重放日誌。
#include <gtk/gtk.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
typedef struct { int x, y, h; } Anchor;
static int order(const void *a, const void *b) {
    const Anchor *x=a,*y=b;
    return x->y != y->y ? x->y-y->y : x->x-y->x;
}
int main(int argc, char **argv) {
    if (argc != 2) return 2;
    GError *error=NULL;
    GdkTexture *t=gdk_texture_new_from_filename(argv[1], &error);
    if (!t) { fprintf(stderr,"%s\n", error->message); g_error_free(error); return 2; }
    int w=gdk_texture_get_width(t), h=gdk_texture_get_height(t), total=w*h;
    unsigned char *p=g_malloc((size_t)total*4), *yellow=g_malloc(total);
    int *queue=g_new(int,total);
    gdk_texture_download(t,p,w*4);
    for (int i=0;i<total;i++) yellow[i]=p[4*i+2]>200 && p[4*i+1]>160 && p[4*i]<70;
    Anchor anchors[64]; int n=0;
    for (int point=0;point<total;point++) {
        if (!yellow[point]) continue;
        int count=1; queue[0]=point; yellow[point]=0;
        int xmin=point%w,xmax=xmin,ymin=point/w,ymax=ymin;
        for (int q=0;q<count;q++) {
            int i=queue[q],x=i%w,y=i/w;
            xmin=MIN(xmin,x); xmax=MAX(xmax,x); ymin=MIN(ymin,y); ymax=MAX(ymax,y);
            int neighbours[]={x>0?i-1:-1,x+1<w?i+1:-1,y>0?i-w:-1,y+1<h?i+w:-1};
            for (int k=0;k<4;k++) if (neighbours[k]>=0 && yellow[neighbours[k]]) {
                yellow[neighbours[k]]=0; queue[count++]=neighbours[k];
            }
        }
        if (ymax-ymin+1>=MAX(20,2*(xmax-xmin+1)) && xmax-xmin+1>=3 && n<64)
            anchors[n++]=(Anchor){xmin,ymin,ymax-ymin+1};
    }
    if (n!=22) { fprintf(stderr,"Expected 22 gradients, found %d: %s\n",n,argv[1]); return 1; }
    qsort(anchors,n,sizeof(Anchor),order);
    int failed=0, modes[]={19,20,21};
    const char *names[]={"plusDarker","plusLighter","opacityMultiply"};
    for (int i=0;i<3;i++) {
        Anchor a=anchors[modes[i]], control=anchors[0];
        double scale=a.h/36.0, cs=control.h/36.0;
        int source=(int)lround(control.y+22*cs)*w+(int)lround(control.x+45*cs);
        int back=(int)lround(a.y+5*scale)*w+(int)lround(a.x+45*scale);
        int mixed=(int)lround(a.y+22*scale)*w+(int)lround(a.x+45*scale);
        printf("%s actual=(",names[i]);
        for (int c=0;c<3;c++) {
            double s=p[4*source+2-c],d=p[4*back+2-c];
            double expected=i==0?MAX(0,s+d-255):i==1?MIN(255,s+d):d*(0.5+s/510);
            int actual=p[4*mixed+2-c];
            printf("%s%d/%d",c?",":"",actual,(int)lround(expected));
            failed|=fabs(actual-expected)>32;
        }
        puts(")");
    }
    printf("P132 pixels %s / 像素%s: %s\n",failed?"FAIL":"PASS",failed?"失敗":"通過",argv[1]);
    g_free(queue); g_free(yellow); g_free(p); g_object_unref(t);
    return failed;
}
