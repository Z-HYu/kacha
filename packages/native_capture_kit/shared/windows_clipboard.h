#pragma once
#include "capture_core.h"
#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <vector>

namespace native_capture_kit {

// Packed to match Win32 BITMAPINFOHEADER / BITMAPV5HEADER layouts so Paint and
// other consumers can parse CF_DIB / CF_DIBV5 without extra SDK headers.
#pragma pack(push, 1)
struct ClipboardDibHeader {
  uint32_t size = 40;
  int32_t width = 0;
  int32_t height = 0;
  uint16_t planes = 1;
  uint16_t bit_count = 32;
  uint32_t compression = 0; // BI_RGB
  uint32_t size_image = 0;
  int32_t x_pels = 0;
  int32_t y_pels = 0;
  uint32_t clr_used = 0;
  uint32_t clr_important = 0;
};
struct ClipboardDibV5Header {
  uint32_t size = 124;
  int32_t width = 0;
  int32_t height = 0;
  uint16_t planes = 1;
  uint16_t bit_count = 32;
  uint32_t compression = 0; // BI_RGB
  uint32_t size_image = 0;
  int32_t x_pels = 0;
  int32_t y_pels = 0;
  uint32_t clr_used = 0;
  uint32_t clr_important = 0;
  uint32_t red_mask = 0x00FF0000;
  uint32_t green_mask = 0x0000FF00;
  uint32_t blue_mask = 0x000000FF;
  uint32_t alpha_mask = 0xFF000000;
  uint32_t cs_type = 0x73524742; // LCS_sRGB
  uint32_t endpoints[9]{};
  uint32_t gamma_red = 0;
  uint32_t gamma_green = 0;
  uint32_t gamma_blue = 0;
  uint32_t intent = 4; // LCS_GM_IMAGES
  uint32_t profile_data = 0;
  uint32_t profile_size = 0;
  uint32_t reserved = 0;
};
#pragma pack(pop)

static_assert(sizeof(ClipboardDibHeader) == 40, "CF_DIB header must be 40 bytes");
static_assert(sizeof(ClipboardDibV5Header) == 124,
              "CF_DIBV5 header must be 124 bytes");

inline void CopyOpaqueBottomUp(const Pixels &pixels, uint8_t *dest) {
  const size_t stride = static_cast<size_t>(pixels.width) * 4;
  for (int y = 0; y < pixels.height; ++y) {
    const auto *src =
        pixels.bgra.data() + static_cast<size_t>(pixels.height - 1 - y) *
                                 pixels.width * 4;
    auto *row = dest + static_cast<size_t>(y) * stride;
    memcpy(row, src, stride);
    for (int x = 0; x < pixels.width; ++x)
      row[static_cast<size_t>(x) * 4 + 3] = 255;
  }
}

inline std::vector<uint8_t> PackClipboardDib(const Pixels &pixels) {
  if (pixels.width <= 0 || pixels.height <= 0 ||
      pixels.bgra.size() !=
          static_cast<size_t>(pixels.width) * pixels.height * 4)
    throw std::runtime_error("Invalid clipboard image");
  ClipboardDibHeader header;
  header.width = pixels.width;
  header.height = pixels.height; // Positive height = bottom-up, required by Paint.
  header.size_image =
      static_cast<uint32_t>(pixels.width) * pixels.height * 4;
  std::vector<uint8_t> packed(sizeof(header) + header.size_image);
  memcpy(packed.data(), &header, sizeof(header));
  CopyOpaqueBottomUp(pixels, packed.data() + sizeof(header));
  return packed;
}

inline std::vector<uint8_t> PackClipboardDibV5(const Pixels &pixels) {
  if (pixels.width <= 0 || pixels.height <= 0 ||
      pixels.bgra.size() !=
          static_cast<size_t>(pixels.width) * pixels.height * 4)
    throw std::runtime_error("Invalid clipboard image");
  ClipboardDibV5Header header;
  header.width = pixels.width;
  header.height = pixels.height;
  header.size_image =
      static_cast<uint32_t>(pixels.width) * pixels.height * 4;
  std::vector<uint8_t> packed(sizeof(header) + header.size_image);
  memcpy(packed.data(), &header, sizeof(header));
  CopyOpaqueBottomUp(pixels, packed.data() + sizeof(header));
  return packed;
}

} // namespace native_capture_kit
