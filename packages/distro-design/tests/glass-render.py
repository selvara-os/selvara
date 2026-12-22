#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
"""Test Glass shader parity or blur framebuffer dimensions in surfaceless EGL."""

import ctypes as C
import hashlib
import statistics
import struct
import sys
import zlib
from pathlib import Path

W, H = 640, 480


def skip(message):
    print(f"SKIP: {message}", file=sys.stderr)
    raise SystemExit(77)


check_blur = sys.argv[1:] == ["--check-blur-framebuffer"]
if len(sys.argv) != 3 and not check_blur:
    raise SystemExit("usage: glass-render.py SHADER GRAIN_PNG | --check-blur-framebuffer")
try:
    EGL = C.CDLL('libEGL.so.1')
    GL = C.CDLL('libGL.so.1')
except OSError as error:
    skip(f"EGL/OpenGL libraries unavailable: {error}")

def proto(lib, name, restype, *args):
    f = getattr(lib, name); f.restype = restype; f.argtypes = args; return f

# EGL surfaceless pbuffer: no desktop window or input surface is created.
EGL.eglGetProcAddress.restype = C.c_void_p
EGL.eglGetProcAddress.argtypes = [C.c_char_p]
get_platform_address = EGL.eglGetProcAddress(b'eglGetPlatformDisplayEXT')
if not get_platform_address:
    skip('EGL_EXT_platform_base unavailable')
get_platform = C.CFUNCTYPE(C.c_void_p, C.c_uint, C.c_void_p, C.POINTER(C.c_int))(get_platform_address)
display = get_platform(0x31DD, None, None)  # EGL_PLATFORM_SURFACELESS_MESA
proto(EGL, 'eglInitialize', C.c_uint, C.c_void_p, C.POINTER(C.c_int), C.POINTER(C.c_int))
major, minor = C.c_int(), C.c_int()
if not EGL.eglInitialize(display, C.byref(major), C.byref(minor)):
    skip('surfaceless EGL initialization failed')
proto(EGL, 'eglBindAPI', C.c_uint, C.c_uint)
if not EGL.eglBindAPI(0x30A2):
    skip('EGL OpenGL API unavailable')
attrs = (C.c_int * 13)(0x3033, 0x0001, 0x3040, 0x0008, 0x3024, 8, 0x3023, 8, 0x3022, 8, 0x3021, 8, 0x3038)
config, count = C.c_void_p(), C.c_int()
proto(EGL, 'eglChooseConfig', C.c_uint, C.c_void_p, C.POINTER(C.c_int), C.POINTER(C.c_void_p), C.c_int, C.POINTER(C.c_int))
if not EGL.eglChooseConfig(display, attrs, C.byref(config), 1, C.byref(count)) or not count.value:
    skip('no RGBA EGL pbuffer config')
proto(EGL, 'eglCreatePbufferSurface', C.c_void_p, C.c_void_p, C.c_void_p, C.POINTER(C.c_int))
surf = EGL.eglCreatePbufferSurface(display, config, (C.c_int * 5)(0x3057, W, 0x3056, H, 0x3038))
proto(EGL, 'eglCreateContext', C.c_void_p, C.c_void_p, C.c_void_p, C.c_void_p, C.POINTER(C.c_int))
ctxattrs = (C.c_int * 7)(0x3098, 4, 0x30FB, 4, 0x30FD, 1, 0x3038)
ctx = EGL.eglCreateContext(display, config, None, ctxattrs)
if not ctx: ctx = EGL.eglCreateContext(display, config, None, (C.c_int * 1)(0x3038))
proto(EGL, 'eglMakeCurrent', C.c_uint, C.c_void_p, C.c_void_p, C.c_void_p, C.c_void_p)
if not surf or not ctx or not EGL.eglMakeCurrent(display, surf, surf, ctx):
    skip('cannot create a current surfaceless OpenGL context')

GL.glGetString.restype = C.c_char_p; GL.glGetString.argtypes=[C.c_uint]
renderer = GL.glGetString(0x1F01).decode()
version = GL.glGetString(0x1F02).decode()
print('renderer:', renderer, '| OpenGL:', version)
if tuple(int(part) for part in version.split()[0].split('.')[:2]) < (4, 4):
    skip('the source shader test requires OpenGL 4.4; Qt shader baking covers legacy backends')

if check_blur:
    gen_tex = proto(GL, 'glGenTextures', None, C.c_int, C.POINTER(C.c_uint))
    gen_fbo = proto(GL, 'glGenFramebuffers', None, C.c_int, C.POINTER(C.c_uint))
    bind_tex = proto(GL, 'glBindTexture', None, C.c_uint, C.c_uint)
    bind_fbo = proto(GL, 'glBindFramebuffer', None, C.c_uint, C.c_uint)
    storage = proto(GL, 'glTexStorage2D', None, C.c_uint, C.c_int, C.c_uint, C.c_int, C.c_int)
    attach = proto(GL, 'glFramebufferTexture2D', None, C.c_uint, C.c_uint, C.c_uint, C.c_uint, C.c_int)
    status = proto(GL, 'glCheckFramebufferStatus', C.c_uint, C.c_uint)
    error = proto(GL, 'glGetError', C.c_uint)
    for w, h in ((0, 8), (8, 0), (1, 8), (8, 1), (64, 64)):
        tex, fbo = C.c_uint(), C.c_uint()
        gen_tex(1, C.byref(tex))
        gen_fbo(1, C.byref(fbo))
        bind_tex(0x0de1, tex)
        bind_fbo(0x8d40, fbo)
        storage(0x0de1, 1, 0x8058, w, h)
        e = error()
        attach(0x8d40, 0x8ce0, 0x0de1, tex, 0)
        f = status(0x8d40)
        expected = (0x501, 0x8cd6) if min(w, h) == 0 else (0, 0x8cd5)
        print(f'{w}x{h}: allocation {e:#06x}, framebuffer {f:#06x}')
        if (e, f) != expected:
            raise SystemExit(f'Unexpected OpenGL result for {w}x{h}')
    raise SystemExit(0)

def gl(name, restype, *args): return proto(GL, name, restype, *args)
GLuint=C.c_uint; GLint=C.c_int; GLsizei=C.c_int; GLchar=C.c_char; GLsizeiptr=C.c_ssize_t
create_shader=gl('glCreateShader',GLuint,GLuint)
shader_source=gl('glShaderSource',None,GLuint,GLsizei,C.POINTER(C.c_char_p),C.POINTER(GLint))
compile_shader=gl('glCompileShader',None,GLuint)
get_shader=gl('glGetShaderiv',None,GLuint,GLuint,C.POINTER(GLint))
get_shader_log=gl('glGetShaderInfoLog',None,GLuint,GLsizei,C.POINTER(GLsizei),C.c_char_p)
create_program=gl('glCreateProgram',GLuint)
attach_shader=gl('glAttachShader',None,GLuint,GLuint)
link_program=gl('glLinkProgram',None,GLuint)
get_program=gl('glGetProgramiv',None,GLuint,GLuint,C.POINTER(GLint))
get_program_log=gl('glGetProgramInfoLog',None,GLuint,GLsizei,C.POINTER(GLsizei),C.c_char_p)

def shader(kind, text):
    sid=create_shader(kind); body=text.encode(); ptr=C.c_char_p(body); shader_source(sid,1,C.byref(ptr),None); compile_shader(sid)
    ok=GLint(); get_shader(sid,0x8B81,C.byref(ok))
    if not ok.value:
        log=C.create_string_buffer(8192); get_shader_log(sid,len(log),None,log); raise RuntimeError(log.value.decode())
    return sid

vertex='''#version 440 core\nlayout(location=0) in vec2 position;\nlayout(location=1) in vec2 uv;\nlayout(location=0) out vec2 qt_TexCoord0;\nvoid main(){ qt_TexCoord0=uv; gl_Position=vec4(position,0.0,1.0); }'''

def build(source):
    p=create_program(); attach_shader(p,shader(0x8B31,vertex)); attach_shader(p,shader(0x8B30,source)); link_program(p)
    ok=GLint(); get_program(p,0x8B82,C.byref(ok))
    if not ok.value:
        log=C.create_string_buffer(8192); get_program_log(p,len(log),None,log); raise RuntimeError(log.value.decode())
    return p

current=Path(sys.argv[1]).read_text()
if current.count("    float grain;") != 1 or "    float pixelRatio;" in current:
    raise RuntimeError('expected the current unused pixelRatio uniform to be absent')
reference=current.replace("    float grain;", "    float grain;\n    float pixelRatio;")
programs={'old':build(reference),'new':build(current)}

# Decode the design's deterministic 8-bit grayscale PNG (filters are checked).
def grain_bytes(path):
    blob=Path(path).read_bytes(); pos=8; width=height=ctype=depth=None; compressed=b''
    while pos<len(blob):
        size=struct.unpack('>I',blob[pos:pos+4])[0]; kind=blob[pos+4:pos+8]; data=blob[pos+8:pos+8+size]; pos+=size+12
        if kind==b'IHDR': width,height,depth,ctype,_,_,_=struct.unpack('>IIBBBBB',data)
        elif kind==b'IDAT': compressed+=data
        elif kind==b'IEND': break
    raw=zlib.decompress(compressed)
    if (width,height,depth,ctype)!=(128,128,8,0): raise RuntimeError('unexpected grain PNG format')
    rows=bytearray()
    for y in range(height):
        start=y*(width+1)
        if raw[start]!=0: raise RuntimeError('unsupported PNG row filter')
        rows+=raw[start+1:start+1+width]
    return bytes(rows)

grain=grain_bytes(sys.argv[2])
gen_tex=gl('glGenTextures',None,GLsizei,C.POINTER(GLuint)); bind_tex=gl('glBindTexture',None,GLuint,GLuint)
texparam=gl('glTexParameteri',None,GLuint,GLuint,GLint); teximage=gl('glTexImage2D',None,GLuint,GLint,GLint,GLsizei,GLsizei,GLint,GLuint,GLuint,C.c_void_p)
gen=GLuint(); gen_tex(1,C.byref(gen)); bind_tex(gen,0x0DE1)
texparam(0x0DE1,0x2801,0x2600); texparam(0x0DE1,0x2800,0x2600); texparam(0x0DE1,0x2802,0x2901); texparam(0x0DE1,0x2803,0x2901)
data=C.create_string_buffer(grain); teximage(0x0DE1,0,0x8229,128,128,0,0x1903,0x1401,data)
active=gl('glActiveTexture',None,GLuint); active(0x84C1); bind_tex(gen,0x0DE1)

# Fullscreen quad; the fragment shader computes its own rounded glass shape.
vertices=(C.c_float*16)(-1,-1,0,1, 1,-1,1,1, -1,1,0,0, 1,1,1,0)
gen_buffers=gl('glGenBuffers',None,GLsizei,C.POINTER(GLuint)); bind_buffer=gl('glBindBuffer',None,GLuint,GLuint); buffer_data=gl('glBufferData',None,GLuint,GLsizeiptr,C.c_void_p,GLuint)
vao_gen=gl('glGenVertexArrays',None,GLsizei,C.POINTER(GLuint)); vao_bind=gl('glBindVertexArray',None,GLuint)
enable=gl('glEnableVertexAttribArray',None,GLuint); attrib=gl('glVertexAttribPointer',None,GLuint,GLint,GLuint,GLuint,GLsizei,C.c_void_p)
vao=GLuint(); vao_gen(1,C.byref(vao)); vao_bind(vao); vbo=GLuint(); gen_buffers(1,C.byref(vbo)); bind_buffer(0x8892,vbo); buffer_data(0x8892,C.sizeof(vertices),vertices,0x88E4)
enable(0); attrib(0,2,0x1406,0,16,C.c_void_p(0)); enable(1); attrib(1,2,0x1406,0,16,C.c_void_p(8))

# std140 values used by the design surface; logical geometry remains fixed
# while physical framebuffer dimensions vary to model different DPRs.
def uniform_block():
    b=bytearray(176)
    struct.pack_into('<16f',b,0,1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1)
    struct.pack_into('<f2ff',b,64,1.0,320.0,240.0,20.0)
    struct.pack_into('<4f',b,96,0.16,0.16,0.17,0.52)
    struct.pack_into('<4f',b,112,1,1,1,1)
    struct.pack_into('<8f',b,128,0.7,0.5,0.3,0.3,0.22,0.03,0.0,0.03)
    return bytes(b)
ubo=GLuint(); gen_buffers(1,C.byref(ubo)); bind_buffer(0x8A11,ubo); ub=C.create_string_buffer(uniform_block()); buffer_data(0x8A11,len(uniform_block()),ub,0x88E4); gl('glBindBufferBase',None,GLuint,GLuint)(0x8A11,0,ubo)
use=gl('glUseProgram',None,GLuint); viewport=gl('glViewport',None,GLint,GLint,GLsizei,GLsizei); draw=gl('glDrawArrays',None,GLuint,GLint,GLsizei); finish=gl('glFinish',None)
read=gl('glReadPixels',None,GLint,GLint,GLsizei,GLsizei,GLuint,GLuint,C.c_void_p); pixelstore=gl('glPixelStorei',None,GLuint,GLint); pixelstore(0x0D05,1)
clear_color=gl('glClearColor',None,C.c_float,C.c_float,C.c_float,C.c_float); clear=gl('glClear',None,GLuint)

for scale in (1.0,1.25,1.5,1.75,2.0):
    width,height=round(320*scale),round(240*scale); viewport(0,0,width,height)
    outputs={}
    for name,p in programs.items():
        use(p); clear_color(0,0,0,0); clear(0x4000); draw(0x0005,0,4); finish()
        pixels=C.create_string_buffer(width*height*4); read(0,0,width,height,0x1908,0x1401,pixels); outputs[name]=pixels.raw
    diffs=sum(a!=b for a,b in zip(outputs['old'],outputs['new']))
    print(f'DPR {scale:g}: {width}x{height}, changed bytes={diffs}, old={hashlib.sha256(outputs["old"]).hexdigest()[:16]}, new={hashlib.sha256(outputs["new"]).hexdigest()[:16]}')
    if diffs: raise RuntimeError(f'shader output changed at DPR {scale}')

# GPU queries use balanced interleaving after a warm-up to avoid clock ramp bias.
gen_queries=gl('glGenQueries',None,GLsizei,C.POINTER(GLuint))
begin_query=gl('glBeginQuery',None,GLuint,GLuint)
end_query=gl('glEndQuery',None,GLuint)
get_query=gl('glGetQueryObjectui64v',None,GLuint,GLuint,C.POINTER(C.c_ulonglong))
width,height=640,480; viewport(0,0,width,height)
results={name:[] for name in programs}
for name,p in programs.items():
    use(p)
    for _ in range(3000): draw(0x0005,0,4)
finish()
for sample in range(10):
    names=['old','new'] if sample%2==0 else ['new','old']
    for name in names:
        use(programs[name])
        query=GLuint(); gen_queries(1,C.byref(query)); begin_query(0x88BF,query.value)
        for _ in range(1000): draw(0x0005,0,4)
        end_query(0x88BF); finish()
        ns=C.c_ulonglong(); get_query(query.value,0x8866,C.byref(ns)); results[name].append(ns.value/1000/1e6)
for name in ('old','new'):
    print(f'GPU time {name}: median {statistics.median(results[name]):.6f} ms/frame; p90={sorted(results[name])[8]:.6f}; samples={[round(v,6) for v in results[name]]}')
