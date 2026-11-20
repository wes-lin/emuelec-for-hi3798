#include <GLES2/gl2.h>
#include <cassert>
#include <cstdio>
#include "glcache.h"
static unsigned writes;
static GLfloat last;
extern "C" void glBindTexture(GLenum, GLuint) {}
extern "C" void glDeleteTextures(GLsizei, const GLuint *) {}
extern "C" void glTexParameterf(GLenum, GLenum, GLfloat value) { ++writes; last=value; }
int main()
{
    GLCache cache;
    GLuint texture=7;
    cache.EnableCache();
    cache.BindTexture(GL_TEXTURE_2D,texture);
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    assert(writes==1 && last==4.f);
    cache.BindTexture(GL_TEXTURE_2D,8);
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    assert(writes==2);
    cache.BindTexture(GL_TEXTURE_2D,7);
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    assert(writes==2);
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,2.5f);
    assert(writes==3 && last==2.5f);
    cache.DeleteTextures(1,&texture);
    cache.BindTexture(GL_TEXTURE_2D,7);
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    assert(writes==4);
    cache.Reset();
    cache.BindTexture(GL_TEXTURE_2D,7);
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    assert(writes==5);
    cache.DisableCache();
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    cache.TexParameterf(GL_TEXTURE_2D,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    assert(writes==7);
    cache.EnableCache();
    cache.BindTexture(GL_TEXTURE_2D,7);
    cache.TexParameterf(GL_TEXTURE_2D,0x8501,0.f);
    cache.TexParameterf(GL_TEXTURE_2D,0x8501,0.f);
    cache.TexParameterf(GL_TEXTURE_CUBE_MAP,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    cache.TexParameterf(GL_TEXTURE_CUBE_MAP,GL_TEXTURE_MAX_ANISOTROPY_EXT,4.f);
    assert(writes==11);
    puts("texture float cache: repeated values, switches, deletion, reset, bypass passed");
}
