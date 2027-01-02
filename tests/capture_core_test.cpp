#include "../packages/native_capture_kit/shared/capture_core.h"
#include "../packages/native_capture_kit/shared/ocr_text.h"
#include "../packages/native_capture_kit/shared/scroll_pacer.h"
#include "../packages/native_capture_kit/shared/windows_clipboard.h"
#include <cassert>
#include <cstring>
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

  const auto mixed = JoinOcrLines({
      {"区", "块", "01", "•", "Kacha", "长", "截", "图"},
      {"Scroll", "capture", "block", "02"},
      {"Hello", "世界"},
  });
  assert(mixed == "区块 01 • Kacha 长截图\nScroll capture block 02\nHello 世界");
  assert(JoinOcrWords({"区", "块"}) == "区块");
  assert(JoinOcrWords({"Scroll", "capture"}) == "Scroll capture");
  assert(NeedsOcrSpace("Kacha", "长截图"));
  assert(!NeedsOcrSpace("长", "截"));

  Pixels image;
  image.width = 2;
  image.height = 2;
  image.bgra = {
      1, 2, 3, 4, 5, 6, 7, 8,     // top row, alpha should become 255
      9, 10, 11, 12, 13, 14, 15, 16, // bottom row
  };
  const auto dib = PackClipboardDib(image);
  assert(dib.size() == 40 + 16);
  ClipboardDibHeader dib_header{};
  memcpy(&dib_header, dib.data(), sizeof(dib_header));
  assert(dib_header.size == 40);
  assert(dib_header.width == 2 && dib_header.height == 2); // bottom-up for Paint
  assert(dib_header.planes == 1 && dib_header.bit_count == 32);
  assert(dib_header.compression == 0);
  assert(dib_header.size_image == 16);
  // First stored row is the original bottom row, with opaque alpha.
  assert(dib[40] == 9 && dib[41] == 10 && dib[42] == 11 && dib[43] == 255);
  assert(dib[48] == 1 && dib[49] == 2 && dib[50] == 3 && dib[51] == 255);
  const auto dibv5 = PackClipboardDibV5(image);
  assert(dibv5.size() == 124 + 16);
  ClipboardDibV5Header v5{};
  memcpy(&v5, dibv5.data(), sizeof(v5));
  assert(v5.size == 124 && v5.height == 2 && v5.compression == 0);
  assert(v5.cs_type == 0x73524742);
  assert(dibv5[124] == 9 && dibv5[127] == 255);

  // capture.html-style repeating numbered blocks, including a Chrome
  // smooth-scroll blend that must not abort a later settled stitch.
  Pixels page;
  page.width = 855;
  page.height = 116 * 12;
  page.bgra.assign(static_cast<size_t>(page.width) * page.height * 4, 255);
  for (int y = 0; y < page.height; ++y) {
    const int block = y / 116, local = y % 116;
    const uint8_t bg = (block % 3 == 2) ? 223 : 255;
    for (int x = 0; x < page.width; ++x) {
      auto i = (static_cast<size_t>(y) * page.width + x) * 4;
      uint8_t v = bg;
      if (local > 20 && local < 48 && x > 24 && x < 520)
        v = ((x * 13 + y * 7 + block * 17) % 5) ? bg : 40;
      if (local > 60 && local < 84 && x > 24 && x < 700)
        v = ((x * 5 + y * 11 + block * 3) % 7) ? bg : 50;
      if (local >= 114)
        v = 180;
      page.bgra[i] = page.bgra[i + 1] = page.bgra[i + 2] = v;
      page.bgra[i + 3] = 255;
    }
  }
  auto crop_page = [&](int top, int height) {
    Pixels p;
    p.width = page.width;
    p.height = height;
    p.bgra.assign(page.bgra.begin() + static_cast<size_t>(top) * page.width * 4,
                  page.bgra.begin() +
                      static_cast<size_t>(top + height) * page.width * 4);
    return p;
  };
  auto start = crop_page(0, 570);
  auto settled = crop_page(156, 570);
  Pixels blended = start;
  for (size_t i = 0; i < blended.bgra.size(); ++i)
    blended.bgra[i] = static_cast<uint8_t>(
        (start.bgra[i] * 5 + settled.bgra[i] * 5 + 5) / 10);
  assert(!ScrollAccumulator::Offset(start, blended).has_value());
  assert(ScrollAccumulator::Offset(start, settled) == 156);
  ScrollAccumulator page_stitch;
  page_stitch.Append(start);
  assert(page_stitch.Append(blended) == -1);
  assert(page_stitch.Image().height == 570);
  assert(page_stitch.Append(settled) == 156);
  int top = 156;
  int expected_height = 726;
  while (top + 116 + 570 <= page.height) {
    top += 116;
    assert(page_stitch.Append(crop_page(top, 570)) == 116);
    expected_height += 116;
  }
  assert(page_stitch.Image().height == expected_height);

  ScrollPacer pacer;
  pacer.Begin(0);
  pacer.Observe(570, false, 0.1);
  assert(pacer.Next(0.2).kind == ScrollPacer::Kind::step);
  pacer.Observe(570, true, 0.6); // smooth-scroll blend
  assert(pacer.Next(0.7).kind == ScrollPacer::Kind::wait);
  pacer.Observe(726, false, 1.0);
  assert(pacer.Next(1.1).kind == ScrollPacer::Kind::wait);
  assert(pacer.Next(1.5).kind == ScrollPacer::Kind::step);
  pacer.Observe(726, true, 1.8);
  assert(pacer.Next(2.0).kind == ScrollPacer::Kind::wait);
  pacer.Observe(726, false, 3.8);
  assert(pacer.Next(3.9).kind == ScrollPacer::Kind::step);
  pacer.Observe(726, false, 6.2);
  assert(pacer.Next(6.3).kind == ScrollPacer::Kind::step);
  pacer.Observe(726, false, 8.6);
  assert(pacer.Next(8.7).kind == ScrollPacer::Kind::step);
  pacer.Observe(726, false, 11.0);
  auto bottom = pacer.Next(11.1);
  assert(bottom.kind == ScrollPacer::Kind::stop);
  assert(bottom.reason.find("底部") != std::string::npos);

  // A +17 px stitch followed by a persistent mismatch must not wait until the
  // 180-second hard limit. After a bounded settle it should step again.
  ScrollPacer stalled;
  stalled.Begin(0);
  stalled.Observe(550, false, 0.1);
  assert(stalled.Next(0.2).kind == ScrollPacer::Kind::step);
  stalled.Observe(567, true, 0.5);
  assert(stalled.Next(1.0).kind == ScrollPacer::Kind::wait);
  assert(stalled.Next(2.0).kind == ScrollPacer::Kind::wait);
  assert(stalled.Next(2.8).kind == ScrollPacer::Kind::step);
  stalled.Observe(567, true, 3.0);
  assert(stalled.Next(5.1).kind == ScrollPacer::Kind::step);
  stalled.Observe(567, true, 5.3);
  assert(stalled.Next(7.4).kind == ScrollPacer::Kind::step);
  stalled.Observe(567, true, 7.6);
  assert(stalled.Next(9.7).kind == ScrollPacer::Kind::step);
  stalled.Observe(567, true, 9.9);
  auto mismatch_stop = stalled.Next(12.0);
  assert(mismatch_stop.kind == ScrollPacer::Kind::stop);
  assert(mismatch_stop.reason.find("拼接") != std::string::npos);
  assert(stalled.Next(20).kind == ScrollPacer::Kind::stop);

  std::cout << "Shared capture core: exact offsets, reverse/duplicate "
               "rejection, no skipped seams, GIF stream, OCR join, "
               "Paint-compatible clipboard DIBs, periodic scroll stitch and "
               "smooth-scroll pacing passed\n";
}
