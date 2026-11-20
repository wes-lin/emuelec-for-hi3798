/* HiSTB HIFB_ALPHA_S ABI: save/restore fullscreen presentation state. */
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
typedef struct { int enable, channel; unsigned char alpha0, alpha1, global, reserved; } Alpha;
int main(int argc,char **argv)
{
    Alpha a;int fd;
    if(argc<2){fprintf(stderr,"usage: histb-fb-alpha get|opaque|restore 'values'\n");return 2;}
    fd=open("/dev/fb0",O_RDWR);if(fd<0){perror("open fb0");return 1;}
    if(ioctl(fd,_IOR('F',92,Alpha),&a)){perror("get alpha");close(fd);return 1;}
    if(!strcmp(argv[1],"get"))printf("%d %d %u %u %u\n",a.enable,a.channel,a.alpha0,a.alpha1,a.global);
    else {
        if(!strcmp(argv[1],"opaque")){a.enable=0;a.channel=0;a.global=255;}
        else if(!strcmp(argv[1],"restore") && argc==3){
            int en,ch,a0,a1,g;char extra;
            if(sscanf(argv[2],"%d %d %d %d %d %c",&en,&ch,&a0,&a1,&g,&extra)!=5 ||
                en<0||en>1||ch<0||ch>1||a0<0||a0>255||a1<0||a1>255||g<0||g>255){close(fd);return 2;}
            a.enable=en;a.channel=ch;a.alpha0=a0;a.alpha1=a1;a.global=g;
        } else {close(fd);return 2;}
        if(ioctl(fd,_IOW('F',93,Alpha),&a)){perror("set alpha");close(fd);return 1;}
    }
    close(fd);return 0;
}
