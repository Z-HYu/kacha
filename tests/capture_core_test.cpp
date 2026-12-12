#include "../packages/native_capture_kit/shared/capture_core.h"
#include <cassert>
#include <iostream>
using namespace native_capture_kit;
int main() {
  Pixels cards;
  cards.width = 400;
  cards.height = 300;
  cards.bgra.assign(400 * 300 * 4, 255);
  assert(DetectRectangles(cards).empty());
  for (int y = 60; y < 210; ++y)
    for (int x = 40; x < 260; ++x) {
      auto i = static_cast<size_t>(y * cards.width + x) * 4;
      cards.bgra[i] = cards.bgra[i + 1] = cards.bgra[i + 2] = 80;
    }
  const auto blocks = DetectRectangles(cards);
  assert(std::any_of(blocks.begin(), blocks.end(), [](const BlockRect &r) {
    return std::abs(r.x - 40) <= 4 && std::abs(r.y - 60) <= 4 &&
           std::abs(r.width - 220) <= 6 && std::abs(r.height - 150) <= 6;
  }));
  Pixels original;
  original.width = 240;
  original.height = 1600;
  original.bgra.resize(240 * 1600 * 4);
  uint64_t seed = 12345;
  for (int y = 0; y < 1600; ++y)
    for (int x = 0; x < 240; ++x) {
      seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
      size_t i = (y * 240 + x) * 4;
      original.bgra[i] = static_cast<uint8_t>(seed >> 32);
      original.bgra[i + 1] = static_cast<uint8_t>((y * 7 + x * 3) % 256);
      original.bgra[i + 2] = static_cast<uint8_t>((y * 13) % 256);
      original.bgra[i + 3] = 255;
    }
  auto crop = [&](int offset) {
    Pixels p;
    p.width = 240;
    p.height = 480;
    p.bgra.assign(original.bgra.begin() + offset * 240 * 4,
                  original.bgra.begin() + (offset + 480) * 240 * 4);
    return p;
  };
  auto a = crop(0), b = crop(83);
  assert(ScrollAccumulator::Offset(a, b) == 83);
  assert(ScrollAccumulator::Offset(a, a) == 0);
  assert(ScrollAccumulator::Offset(b, a) == -83);
  ScrollAccumulator stitch;
  stitch.Append(a);
  stitch.Append(b);
  stitch.Append(a);
  stitch.Append(b);
  stitch.Append(crop(237));
  stitch.Append(crop(380));
  assert(stitch.Image().height == 860);
  assert(std::equal(stitch.Image().bgra.begin(), stitch.Image().bgra.end(),
                    original.bgra.begin()));
  Pixels flat;
  flat.width = 240;
  flat.height = 480;
  flat.bgra.assign(240 * 480 * 4, 255);
  assert(!ScrollAccumulator::Offset(a, flat).has_value());
  int previous = stitch.Image().height;
  stitch.Append(flat);
  assert(stitch.Image().height == previous);
  auto path = std::filesystem::temp_directory_path() / "kacha-core-test.gif";
  GifStream gif(path, 240, 480);
  gif.Append(a, 10.0);
  gif.Append(b, 10.4);
  gif.Finish();
  std::ifstream input(path, std::ios::binary);
  std::string header(6, '\0');
  input.read(header.data(), 6);
  assert(header == "GIF89a");
  // Header + global palette + NETSCAPE extension + four GCE prefix bytes.
  input.seekg(13 + 768 + 19 + 4);
  assert(input.get() == 40 && input.get() == 0);
  input.seekg(-1, std::ios::end);
  assert(input.get() == 0x3B);
  input.close();
  std::filesystem::remove(path);
  std::cout << "Shared capture core: exact offsets, reverse/duplicate "
               "rejection, no skipped seams, GIF stream passed\n";
}
