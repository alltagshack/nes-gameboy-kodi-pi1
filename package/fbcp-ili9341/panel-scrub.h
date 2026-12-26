// Opt-in panel scrub, enabled by the marker /roms/panel-scrub (S15fbcp
// exports it as the environment variable "panel_scrub").
//
// Every 500 ms one quarter of the panel is marked as changed, round robin, so
// a stale fragment left behind by a partial or corrupted SPI transfer cannot
// stay on the panel forever.  Inverting the previous frame for that quarter
// makes the diff report every pixel of it as changed; the submit loop copies
// the current framebuffer back over the previous one for every span it sends,
// which removes the inversion again.
//
// It is off by default: it forces a transfer of a quarter of the panel every
// 500 ms even on a completely static screen, which costs CPU and power.  It was
// needed while panel-half showed only every second source row (the black rows
// could never be refreshed); that mode is gone.

#pragma once

#include <stdint.h>
#include <stdlib.h>

#include "tick.h"

// Copies the current framebuffer over the previous one for the due quarter
// (inverted), so the next diff sends it.  Does nothing between scrubs.
static void PanelScrubQuarter(uint16_t *framebuffer, uint16_t *prevFramebuffer,
                              int width, int height, int stridePixels)
{
  static uint64_t lastScrub = 0;
  static int quarter = 0;

  const uint64_t now = tick();
  if (now - lastScrub < 500000ULL)
    return;
  lastScrub = now;

  const int quarterHeight = height / 4;
  const int y0 = quarter * quarterHeight;
  const int y1 = (quarter == 3) ? height : y0 + quarterHeight;
  quarter = (quarter + 1) & 3;

  for (int y = y0; y < y1; ++y)
  {
    uint16_t *cur = framebuffer + (size_t)y * stridePixels;
    uint16_t *prev = prevFramebuffer + (size_t)y * stridePixels;
    for (int x = 0; x < width; ++x)
      prev[x] = cur[x] ^ 0xFFFF;
  }
}
