#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>

typedef struct { const unsigned char *p; size_t n, pos; unsigned byte; int bit; } BR;
static int bitread(BR *r, unsigned *out) {
    if (r->bit == 8) {
        if (r->pos >= r->n) return 0;
        r->byte = r->p[r->pos++]; r->bit = 0;
    }
    *out = r->byte & 1u; r->byte >>= 1; r->bit++;
    return 1;
}
static int bits_le(BR *r, int n, unsigned *out) {
    unsigned v=0, b; for(int i=0;i<n;i++){if(!bitread(r,&b))return 0;v|=b<<i;}*out=v;return 1;
}
static int bits_be(BR *r, int n, unsigned *out) {
    unsigned v=0,b;for(int i=0;i<n;i++){if(!bitread(r,&b))return 0;v=(v<<1)|b;}*out=v;return 1;
}
static int copy_length(BR *r, int *out) {
    unsigned b,c;
    if(!bits_be(r,2,&b)) return 0;
    switch(b){
      case 0:
        if(!bits_be(r,2,&b))return 0;
        switch(b){
          case 0:
            if(!bits_be(r,2,&b))return 0;
            switch(b){
              case 0: if(!bitread(r,&c))return 0; if(c){if(!bits_le(r,7,&b))return 0;*out=136+(int)b;}else{if(!bits_le(r,8,&b))return 0;*out=264+(int)b;}return 1;
              case 1: if(!bits_le(r,6,&b))return 0;*out=72+(int)b;return 1;
              case 2: if(!bits_le(r,5,&b))return 0;*out=40+(int)b;return 1;
              case 3: if(!bits_le(r,4,&b))return 0;*out=24+(int)b;return 1;
            } return 0;
          case 1:
            if(!bitread(r,&c))return 0;
            if(c){if(!bits_le(r,2,&b))return 0;*out=12+(int)b;}
            else {if(!bits_le(r,3,&b))return 0;*out=16+(int)b;} return 1;
          case 2:
            if(!bitread(r,&c))return 0;
            if(c){*out=9;return 1;}
            if(!bitread(r,&c))return 0;*out=10+(int)c;return 1;
          case 3: *out=8;return 1;
        } return 0;
      case 1:
        if(!bitread(r,&c))return 0;
        if(c){*out=5;return 1;}
        if(!bitread(r,&c))return 0;*out=c?6:7;return 1;
      case 2:
        if(!bitread(r,&c))return 0;*out=c?2:4;return 1;
      case 3: *out=3;return 1;
    } return 0;
}
static int upper_offset(BR *r, unsigned *out) {
    unsigned b,c;
    if(!bits_be(r,2,&b))return 0;
    switch(b){
      case 0:
        if(!bitread(r,&c))return 0;
        if(c){if(!bits_be(r,4,&b))return 0;*out=0x27-b;return 1;}
        if(!bitread(r,&c))return 0;
        if(c){if(!bits_be(r,3,&b))return 0;*out=0x2f-b;return 1;}
        if(!bits_be(r,4,&b))return 0;*out=0x3f-b;return 1;
      case 1:
        if(!bits_be(r,4,&b))return 0;
        if(b)*out=0x16-b;
        else {if(!bitread(r,&c))return 0;*out=0x17-c;}
        return 1;
      case 2:
        if(!bitread(r,&b)||!bitread(r,&c))return 0;
        b=(b<<1)|c;
        switch(b){case 0:if(!bitread(r,&c))return 0;*out=c?5:6;return 1;
          case 1:if(!bitread(r,&c))return 0;*out=c?3:4;return 1;
          case 2:*out=2;return 1;case 3:*out=1;return 1;}
        return 0;
      case 3:*out=0;return 1;
    } return 0;
}
static int explode(const unsigned char *src, size_t n, unsigned char **outp, size_t *outn, size_t *used) {
    if(n<2 || src[0]>1 || src[1]<4 || src[1]>6){fprintf(stderr,"bad PKWARE header (%02x %02x)\n",n>0?src[0]:0,n>1?src[1]:0);return 2;}
    int dict_bits=src[1], dict_size=1<<(dict_bits+8);
    unsigned char *dict=calloc(dict_size,1), *out=NULL; size_t cap=0,len=0; unsigned win=0;
    BR r={src,n,2,0,8};
    for(size_t steps=0; steps<100000000; steps++){
        unsigned flag;
        if(!bitread(&r,&flag)){fprintf(stderr,"unexpected EOF before end marker\n");free(dict);free(out);return 3;}
        if(flag){
            int clen; unsigned up, low;
            if(!copy_length(&r,&clen)){fprintf(stderr,"EOF decoding copy length\n");free(dict);free(out);return 4;}
            if(clen==519) break;
            if(!upper_offset(&r,&up)){fprintf(stderr,"EOF decoding offset\n");free(dict);free(out);return 5;}
            int more=(clen==2)?2:dict_bits;
            if(!bits_le(&r,more,&low)){fprintf(stderr,"EOF decoding offset bits\n");free(dict);free(out);return 6;}
            unsigned off=(up<<more)|low;
            if(clen > 0x1000000 || len + (size_t)clen > 512u*1024u*1024u){fprintf(stderr,"output size limit\n");free(dict);free(out);return 7;}
            for(int j=0;j<clen;j++){
                unsigned char ch=dict[(win-off)&(dict_size-1)];
                win=(win+1)&(dict_size-1); dict[win]=ch;
                if(len==cap){size_t nc=cap?cap*2:65536;if(nc<len+1)nc=len+1;unsigned char *q=realloc(out,nc);if(!q){free(dict);free(out);return 8;}out=q;cap=nc;}
                out[len++]=ch;
            }
        } else {
            unsigned ch;
            if(src[0]) {fprintf(stderr,"encoded literals unsupported\n");free(dict);free(out);return 9;}
            if(!bits_le(&r,8,&ch)){fprintf(stderr,"EOF decoding literal\n");free(dict);free(out);return 10;}
            win=(win+1)&(dict_size-1);dict[win]=(unsigned char)ch;
            if(len==cap){size_t nc=cap?cap*2:65536;if(nc<len+1)nc=len+1;unsigned char*q=realloc(out,nc);if(!q){free(dict);free(out);return 8;}out=q;cap=nc;}
            out[len++]=(unsigned char)ch;
        }
    }
    free(dict); *outp=out;*outn=len;*used=r.pos;return 0;
}
int main(int argc,char **argv){
    if(argc<5){fprintf(stderr,"Usage: %s input offset compressed_size output\n",argv[0]);return 1;}
    unsigned long long off=strtoull(argv[2],NULL,0), sz=strtoull(argv[3],NULL,0);
    FILE *f=fopen(argv[1],"rb");if(!f){perror("input");return 1;}
    if(fseek(f,(long)off,SEEK_SET)){perror("seek");fclose(f);return 1;}
    unsigned char *src=malloc((size_t)sz);if(!src){fprintf(stderr,"alloc input failed\n");fclose(f);return 1;}
    size_t got=fread(src,1,(size_t)sz,f);fclose(f);if(got!=sz){fprintf(stderr,"short read %zu/%llu\n",got,sz);free(src);return 1;}
    unsigned char *out=NULL;size_t outn=0,used=0;int rc=explode(src,got,&out,&outn,&used);free(src);if(rc){free(out);return rc;}
    FILE *g=fopen(argv[4],"wb");if(!g){perror("output");free(out);return 1;}
    fwrite(out,1,outn,g);fclose(g);fprintf(stderr,"decompressed %zu bytes; consumed %zu input bytes\n",outn,used);free(out);return 0;
}
