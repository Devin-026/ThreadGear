#include "Reader.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zstd.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

// Only forward settings events to Swift. Never buffer an entire conversation.
#define CHUNK 131072
#define MAX_EVENT (1024*1024)
typedef struct {
    unsigned char line[MAX_EVENT];
    size_t length;
    int skip;
} Lines;
static int relevant(Lines *l) {
    static const char marker[]="\"thread_settings_applied\"";
    return memmem(l->line,l->length < 240 ? l->length : 240,marker,sizeof(marker)-1)!=NULL;
}
static int feed(Lines *l,const unsigned char *p,size_t n,void *ctx,SettingsHandler handler) {
    while (n) {
        const unsigned char *end=memchr(p,'\n',n);
        size_t len=end ? (size_t)(end-p) : n;
        if (!l->skip) {
            size_t copy=len < MAX_EVENT-l->length ? len : MAX_EVENT-l->length;
            memcpy(l->line+l->length,p,copy);
            l->length+=copy;
            if ((end || l->length>=240) && !relevant(l)) l->skip=1;
            if (!l->skip && copy!=len) return 0;
            if (end && !l->skip) handler(ctx,l->line,l->length);
        }
        if (!end) break;
        p=end+1;n-=len+1;
        l->length=0;l->skip=0;
    }
    return 1;
}
int readSettings(const char *file,int compressed,void *context,SettingsHandler handler) {
    int fd=open(file,O_RDONLY|O_NOFOLLOW|O_NONBLOCK);
    if(fd<0) return 0;
    struct stat st;
    if(fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_size>536870912) {close(fd);return 0;}
    FILE *f=fdopen(fd,"rb");
    if(!f){close(fd);return 0;}
    Lines *lines=calloc(1,sizeof(Lines));
    unsigned char *src=malloc(CHUNK),*dst=malloc(CHUNK);
    ZSTD_DStream *stream=compressed ? ZSTD_createDStream() : NULL;
    int ok=0;
    if(!src||!dst||!lines||(compressed&&!stream)) goto done;
    if(compressed && (ZSTD_isError(ZSTD_initDStream(stream)) ||
       ZSTD_isError(ZSTD_DCtx_setParameter(stream,ZSTD_d_windowLogMax,27)))) goto done;
    size_t size,total=0,remaining=0;
    while((size=fread(src,1,CHUNK,f))) {
        if(!compressed){if(!feed(lines,src,size,context,handler))goto done;continue;}
        ZSTD_inBuffer in={src,size,0};
        while(in.pos<in.size){
            ZSTD_outBuffer out={dst,CHUNK,0};
            remaining=ZSTD_decompressStream(stream,&out,&in);
            total+=out.pos;
            if(ZSTD_isError(remaining)||total>536870912||!feed(lines,dst,out.pos,context,handler))goto done;
        }
    }
    if(ferror(f)||remaining)goto done;
    if(lines->length && !lines->skip && relevant(lines))handler(context,lines->line,lines->length);
    ok=1;
done:
    ZSTD_freeDStream(stream);free(lines);free(src);free(dst);fclose(f);return ok;
}
