// C replacements for the hand-written ARMv6 assembly in diff.cpp.
//
// GCC 14 cannot compile the original asm ("asm operand has impossible
// constraints" - it clobbers r0-r10 and needs four operand registers), so
// fbcp-ili9341.mk wraps the asm in "#if 0" and includes this file instead.
//
// The contract is the same as the assembly:
//   coarse_linear_diff()          returns the start of the first 16-pixel
//                                 group that differs, or the pixel count if
//                                 nothing differs.
//   coarse_backwards_linear_diff() returns a pixel index at or after the last
//                                 changed pixel, so the caller can walk back
//                                 to it.
// Unlike the assembly, both stay inside the framebuffer bounds: the asm always
// read a full 16-pixel group, even at the very end.

#pragma once

#include <stdint.h>
#include <string.h>

static int coarse_linear_diff(uint16_t *framebuffer, uint16_t *prevFramebuffer, uint16_t *framebufferEnd)
{
  const int numPixels = (int)(framebufferEnd - framebuffer);
  int i = 0;
  while (i + 16 <= numPixels)
  {
    if (memcmp(framebuffer + i, prevFramebuffer + i, 16 * sizeof(uint16_t)) != 0)
      return i;
    i += 16;
  }
  if (i < numPixels && memcmp(framebuffer + i, prevFramebuffer + i, (numPixels - i) * sizeof(uint16_t)) != 0)
    return i;
  return numPixels;
}

static int coarse_backwards_linear_diff(uint16_t *framebuffer, uint16_t *prevFramebuffer, uint16_t *framebufferEnd)
{
  const int numPixels = (int)(framebufferEnd - framebuffer);
  int i = numPixels;
  while (i > 0)
  {
    const int step = (i >= 16) ? 16 : i;
    const int j = i - step;
    if (memcmp(framebuffer + j, prevFramebuffer + j, (size_t)step * sizeof(uint16_t)) != 0)
      return (i < numPixels) ? i : numPixels - 1; // never point one past the end, the caller dereferences it
    i = j;
  }
  return 0;
}
