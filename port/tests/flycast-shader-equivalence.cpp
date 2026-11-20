#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cassert>
#include "flycast-shader-source.h"
static GLuint compile(GLenum kind,const char* source)
{
    GLuint s=glCreateShader(kind);glShaderSource(s,1,&source,NULL);glCompileShader(s);
    GLint ok;glGetShaderiv(s,GL_COMPILE_STATUS,&ok);
    if(!ok){char log[4096];glGetShaderInfoLog(s,sizeof(log),NULL,log);fprintf(stderr,"%s\n",log);exit(2);}return s;
}
static void render(const int p[13],unsigned char *pixels)
{
    char vs[8192],fs[8192];
    snprintf(vs,sizeof(vs),VertexShaderSource,"#version 100","0",p[8]);
    snprintf(fs,sizeof(fs),PixelPipelineShader,"#version 100","0",p[0],p[1],p[2],p[3],p[4],p[5],p[6],p[7],p[8],p[9],p[10],p[11],p[12]);
    GLuint v=compile(GL_VERTEX_SHADER,vs),f=compile(GL_FRAGMENT_SHADER,fs),prog=glCreateProgram();
    glAttachShader(prog,v);glAttachShader(prog,f);glLinkProgram(prog);
    GLint ok;glGetProgramiv(prog,GL_LINK_STATUS,&ok);assert(ok);glUseProgram(prog);
    auto loc=[&](const char *n){return glGetUniformLocation(prog,n);};
    GLfloat identity[]={1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1};
    glUniformMatrix4fv(loc("normal_matrix"),1,GL_FALSE,identity);
    glUniform4f(loc("depth_scale"),0,1,0,0);
    glUniform1f(loc("sp_FOG_DENSITY"),1);glUniform1f(loc("cp_AlphaTestValue"),.4f);
    GLfloat ram[]={.7f,.2f,.1f},vert[]={.2f,.4f,.8f};
    glUniform3fv(loc("sp_FOG_COL_RAM"),1,ram);glUniform3fv(loc("sp_FOG_COL_VERT"),1,vert);
    glUniform4f(loc("fog_clamp_min"),.1f,.1f,.1f,.1f);glUniform4f(loc("fog_clamp_max"),.8f,.8f,.8f,.8f);
    glUniform1f(loc("trilinear_alpha"),.75f);glUniform1i(loc("palette_index"),3);
    glUniform1i(loc("tex"),0);glUniform1i(loc("fog_table"),1);glUniform1i(loc("palette"),2);
    for(int i=0;i<8;i++)glDisableVertexAttribArray(i);
    const GLfloat pos[]={-1,-1,1, 1,-1,1, -1,1,1, 1,1,1};
    GLint a=glGetAttribLocation(prog,"in_pos");assert(a>=0);
    glVertexAttribPointer(a,3,GL_FLOAT,GL_FALSE,0,pos);glEnableVertexAttribArray(a);
    a=glGetAttribLocation(prog,"in_base");if(a>=0)glVertexAttrib4f(a,.8f,.4f,.2f,.3f);
    a=glGetAttribLocation(prog,"in_offs");if(a>=0)glVertexAttrib4f(a,.1f,.2f,.3f,.4f);
    a=glGetAttribLocation(prog,"in_uv");if(a>=0)glVertexAttrib2f(a,.5f,.5f);
    glClearColor(.07f,.13f,.19f,.23f);glClear(GL_COLOR_BUFFER_BIT);
    glDrawArrays(GL_TRIANGLE_STRIP,0,4);glReadPixels(0,0,16,16,GL_RGBA,GL_UNSIGNED_BYTE,pixels);
    assert(glGetError()==GL_NO_ERROR);
    glDeleteProgram(prog);glDeleteShader(v);glDeleteShader(f);
}
int main()
{
    auto platform=(PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
    EGLDisplay d=platform ? platform(0x31DD,EGL_DEFAULT_DISPLAY,NULL) : eglGetDisplay(EGL_DEFAULT_DISPLAY);
    assert(eglInitialize(d,NULL,NULL));assert(eglBindAPI(EGL_OPENGL_ES_API));
    EGLint attrs[]={EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_NONE};
    EGLConfig cfg;EGLint n;assert(eglChooseConfig(d,attrs,&cfg,1,&n) && n);
    EGLint surf[]={EGL_WIDTH,16,EGL_HEIGHT,16,EGL_NONE},ctx[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE};
    EGLSurface s=eglCreatePbufferSurface(d,cfg,surf);EGLContext c=eglCreateContext(d,cfg,EGL_NO_CONTEXT,ctx);
    assert(eglMakeCurrent(d,s,s,c));glViewport(0,0,16,16);
    GLuint textures[3];glGenTextures(3,textures);
    unsigned char colors[3][4]={{51,153,179,128},{100,100,100,100},{20,90,200,150}};
    for(int i=0;i<3;i++){
        glActiveTexture(GL_TEXTURE0+i);glBindTexture(GL_TEXTURE_2D,textures[i]);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_NEAREST);glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_NEAREST);
        glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,1,1,0,GL_RGBA,GL_UNSIGNED_BYTE,colors[i]);
    }
    unsigned cases=0;unsigned char before[1024],after[1024];
    for(int texture=0;texture<2;texture++)for(int alpha=0;alpha<2;alpha++)for(int ignore=0;ignore<2;ignore++)
    for(int shade=0;shade<4;shade++)for(int fog=0;fog<4;fog++)for(int gouraud=0;gouraud<2;gouraud++) {
        int original[]={int(cases%2),0,alpha,texture,ignore,shade,int((cases/2)%2),fog,gouraud,int(cases%7==0),int(cases%3==0),int(cases%5==0),int(cases%11==0)};
        int candidate[13];memcpy(candidate,original,sizeof(original));canonicalize(candidate);
        render(original,before);render(candidate,after);
        if(memcmp(before,after,sizeof(before))){fprintf(stderr,"pixel mismatch case=%u\n",cases);return 1;}
        cases++;
    }
    for(int is_gles=0;is_gles<2;is_gles++) {
        gl.is_gles=is_gles;gl.gl_major=3;
        int state[]={1,1,0,0,1,3,1,3,1,1,1,1,1},before_state[13];
        memcpy(before_state,state,sizeof(state));canonicalize(state);
        assert(!memcmp(before_state,state,sizeof(state)));
    }
    printf("GLES2 shader equivalence: %u cases, exact RGBA readback equality\n",cases);
    eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);eglDestroyContext(d,c);eglDestroySurface(d,s);eglTerminate(d);
}
