#!/usr/bin/env python3
"""Compile the actual Flycast GLSL and canonicalizer, compare GLES2 readbacks."""
import pathlib, re, subprocess, sys, tempfile
source=pathlib.Path(sys.argv[1])
text=source.read_text()
vs=re.search(r'VertexShaderSource = R"\((.*?)\)";',text,re.S).group(1)
fs=re.search(r'PixelPipelineShader =\s*R"\((.*?)\)";',text,re.S).group(1)
body=text[text.index('// GLES2 has no flat/smooth qualifier;'):text.index('\tu32 rv=0;',text.index('// GLES2 has no flat/smooth qualifier;'))]
names=['cp_AlphaTest','pp_InsideClipping','pp_UseAlpha','pp_Texture','pp_IgnoreTexA','pp_ShadInstr','pp_Offset','pp_FogCtrl','pp_Gouraud','pp_BumpMap','fog_clamping','trilinear','palette']
with tempfile.TemporaryDirectory() as tmp:
    header='static const char *VertexShaderSource=R"('+vs+')";\nstatic const char *PixelPipelineShader=R"('+fs+')";\n'
    header+='static struct {bool is_gles; int gl_major;} gl={true,2};\nstatic void canonicalize(int (&p)[13]) {\n'
    header+=''.join(f'int &{name}=p[{i}];\n' for i,name in enumerate(names) if re.search(r'\b'+name+r'\b',body))
    header+=body+'}\n'
    pathlib.Path(tmp,'flycast-shader-source.h').write_text(header)
    subprocess.run(['g++','-std=c++11','-O2','-I',tmp,str(pathlib.Path(__file__).with_name('flycast-shader-equivalence.cpp')),'-lEGL','-lGLESv2','-o',tmp+'/test'],check=True)
    subprocess.run([tmp+'/test'],check=True)
