#!/bin/sh
# Make software decoded video renderable on the Raspberry Pi.
#
# Kodi 18 on rbpi registers only the MMAL renderer (see
# CWinSystemRpiGLESContext::InitWindowSystem), and CMMALRenderer can only
# present MMAL buffers: AddVideoPicture() dynamic_casts the picture's buffer
# to CMMALBuffer and dereferences the result - assert() is compiled out of
# this build.  A frame that had to be decoded in software therefore arrived
# as a plain CVideoBufferFFmpeg and Kodi died with SIGSEGV in
# CVideoBuffer::Acquire() before the first frame was shown.  That is what
# happened with out.ogv (1920x1072 Theora): the VideoCore decoder rejects
# Theora with EINVAL, so Kodi falls back to FFmpeg.
#
# Three changes, all idempotent:
#   1. build the GLES renderer for rbpi too (upstream limits it to
#      android/ios/aml/gbm/wayland),
#   2. register it as the "default" renderer, which
#      CRenderManager::CreateRenderer() uses as the fallback,
#   3. make the MMAL renderer decline frames it cannot present, so that
#      fallback is actually taken - plus a NULL guard in AddVideoPicture(),
#   4. define GL_RGBA16F_EXT, which vc-userland's older gl2ext.h lacks.
#
# Usage: mmal-software-renderer.sh <kodi-source-dir>

set -eu

SRC="${1:?usage: mmal-software-renderer.sh <kodi-source-dir>}"

fail()
{
	echo "mmal-software-renderer: $*" >&2
	exit 1
}

# --- 1. build the GLES renderer for rbpi ------------------------------------
for f in \
	"$SRC/xbmc/cores/VideoPlayer/VideoRenderers/CMakeLists.txt" \
	"$SRC/xbmc/cores/VideoPlayer/VideoRenderers/VideoShaders/CMakeLists.txt"
do
	[ -f "$f" ] || fail "missing $f"
	if ! grep -q 'rbpi: software renderer' "$f"; then
		# Replace the whole multi-line platform condition (android OR ios OR
		# aml OR gbm OR wayland) with a plain OPENGLES_FOUND test.
		sed -i '/^if(OPENGLES_FOUND AND (CORE_PLATFORM_NAME_LC STREQUAL android OR$/,/^ *CORE_PLATFORM_NAME_LC STREQUAL wayland))$/c\
if(OPENGLES_FOUND) # rbpi: software renderer for non-MMAL frames' "$f"
	fi
	grep -q 'rbpi: software renderer' "$f" || fail "platform condition not replaced in $f"
done

# --- 2. register it as the "default" fallback -------------------------------
f="$SRC/xbmc/windowing/rpi/WinSystemRpiGLESContext.cpp"
[ -f "$f" ] || fail "missing $f"
if ! grep -q 'CLinuxRendererGLES::Register();' "$f"; then
	sed -i 's|^#include "cores/VideoPlayer/VideoRenderers/RenderFactory.h"$|#include "cores/VideoPlayer/VideoRenderers/RenderFactory.h"\n#include "cores/VideoPlayer/VideoRenderers/LinuxRendererGLES.h"|' "$f"
	sed -i 's|^  MMAL::CMMALRenderer::Register();$|  MMAL::CMMALRenderer::Register();\n  CLinuxRendererGLES::Register();|' "$f"
fi
grep -q '#include "cores/VideoPlayer/VideoRenderers/LinuxRendererGLES.h"' "$f" || fail "include not added to $f"
grep -q '^  CLinuxRendererGLES::Register();$' "$f" || fail "register call not added to $f"

# --- 3. let the MMAL renderer decline what it cannot show -------------------
f="$SRC/xbmc/cores/VideoPlayer/VideoRenderers/HwDecRender/MMALRenderer.cpp"
[ -f "$f" ] || fail "missing $f"

if ! grep -q 'rbpi: software frames' "$f"; then
	sed -i 's|^  return new CMMALRenderer();$|  // rbpi: software frames - only MMAL buffers can be presented here. A\n  // software decoded frame (Theora through FFmpeg, for instance) is a\n  // plain CVideoBuffer and would be dereferenced as NULL in\n  // AddVideoPicture(), so decline it: CRenderManager::CreateRenderer()\n  // then falls through to the registered "default" renderer.\n  if (buffer \&\& !dynamic_cast<CMMALBuffer*>(buffer))\n    return nullptr;\n  return new CMMALRenderer();|' "$f"
fi
grep -q 'rbpi: software frames' "$f" || fail "CMMALRenderer::Create not patched"

if ! grep -q 'non-MMAL video buffer' "$f"; then
	sed -i 's|^  assert(buffer);$|  // rbpi: software frames safety net - drop the frame instead of\n  // dereferencing NULL, assert() is compiled out of this build.\n  if (!buffer)\n  {\n    CLog::Log(LOGERROR, "%s::%s - non-MMAL video buffer %p, dropping frame", CLASSNAME, __func__, static_cast<void*>(pic.videoBuffer));\n    return;\n  }|' "$f"
fi
grep -q 'non-MMAL video buffer' "$f" || fail "CMMALRenderer::AddVideoPicture not patched"

# --- 4. GL_RGBA16F_EXT is missing from vc-userland's gl2ext.h ---------------
# The bundled GLES2 headers predate GL_EXT_color_buffer_half_float, so the
# convolution shader would not compile.  Only used when the extension is
# reported at runtime, so the plain definition is safe.
f="$SRC/xbmc/cores/VideoPlayer/VideoRenderers/VideoShaders/VideoFilterShaderGLES.cpp"
[ -f "$f" ] || fail "missing $f"
if ! grep -q '^#define GL_RGBA16F_EXT' "$f"; then
	sed -i 's|^#include "rendering/gles/RenderSystemGLES.h"$|#include "rendering/gles/RenderSystemGLES.h"\n\n// vc-userland ships an older gl2ext.h without GL_EXT_color_buffer_half_float,\n// so GL_RGBA16F_EXT is undeclared here.  ConvolutionFilterShader only uses it\n// when GL_EXT_color_buffer_float is present at runtime.\n#ifndef GL_RGBA16F_EXT\n#define GL_RGBA16F_EXT 0x881A\n#endif|' "$f"
fi
grep -q '^#define GL_RGBA16F_EXT' "$f" || fail "GL_RGBA16F_EXT fallback not added to $f"

echo "mmal-software-renderer: all changes applied"
