#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <limits>
#include <optional>
#include <stdexcept>
#include <vector>
namespace native_capture_kit {
struct Pixels {
  int width = 0, height = 0;
  std::vector<uint8_t> bgra;
};
struct BlockRect {
  int x, y, width, height;
};
inline std::vector<BlockRect> DetectRectangles(const Pixels &p) {
  struct Edge {
    int x, right, y;
  };
  std::vector<Edge> previous;
  std::vector<BlockRect> result;
  auto gray = [&](int x, int y) {
    auto n = (static_cast<size_t>(std::clamp(y, 0, p.height - 1)) * p.width +
              std::clamp(x, 0, p.width - 1)) *
             4;
    return (p.bgra[n] * 29 + p.bgra[n + 1] * 150 + p.bgra[n + 2] * 77) >> 8;
  };
  for (int y = 3; y < p.height - 3; y += 2) {
    int start = -1;
    for (int x = 3; x < p.width - 2; ++x) {
      bool edge = std::abs(gray(x, y + 1) - gray(x, y - 2)) > 35;
      if (edge && start < 0)
        start = x;
      if ((!edge || x == p.width - 3) && start >= 0) {
        int end = x;
        if (end - start >= 80) {
          for (auto it = previous.rbegin(); it != previous.rend(); ++it) {
            int height = y - it->y;
            if (height < 56 || std::abs(it->x - start) > 5 ||
                std::abs(it->right - end) > 5)
              continue;
            int score = 0;
            for (int n = 1; n <= 5; ++n) {
              int yy = it->y + height * n / 6;
              score += std::abs(gray(start - 2, yy) - gray(start + 2, yy)) > 30;
              score += std::abs(gray(end - 2, yy) - gray(end + 2, yy)) > 30;
            }
            if (score >= 6 &&
                static_cast<int64_t>(end - start) * height <
                    static_cast<int64_t>(p.width) * p.height * 9 / 10) {
              BlockRect rect{std::max(0, start - 2), std::max(0, it->y - 2),
                             end - start + 4, height + 4};
              bool duplicate = false;
              for (const auto &old : result)
                if (std::abs(old.x - rect.x) < 8 &&
                    std::abs(old.y - rect.y) < 8 &&
                    std::abs(old.width - rect.width) < 12 &&
                    std::abs(old.height - rect.height) < 12) {
                  duplicate = true;
                  break;
                }
              if (!duplicate)
                result.push_back(rect);
              break;
            }
          }
          previous.push_back({start, end, y});
          if (previous.size() > 1024)
            previous.erase(previous.begin(), previous.begin() + 256);
          if (result.size() >= 48)
            return result;
        }
        start = -1;
      }
    }
  }
  return result;
}
class ScrollAccumulator {
  Pixels reference_, result_;
  static std::vector<uint8_t> Gray(const Pixels &p) {
    int w = std::min(128, p.width);
    std::vector<uint8_t> gray(static_cast<size_t>(w) * p.height);
    for (int y = 0; y < p.height; ++y)
      for (int x = 0; x < w; ++x) {
        auto i = (static_cast<size_t>(y) * p.width + x * p.width / w) * 4;
        gray[static_cast<size_t>(y) * w + x] = static_cast<uint8_t>(
            (p.bgra[i] * 29 + p.bgra[i + 1] * 150 + p.bgra[i + 2] * 77) >> 8);
      }
    return gray;
  }

public:
  static std::optional<int> Offset(const Pixels &a, const Pixels &b) {
    if (a.width != b.width || a.height != b.height || a.height < 48)
      return std::nullopt;
    auto ga = Gray(a), gb = Gray(b);
    int w = std::min(128, a.width), h = a.height, margin = std::max(8, h / 10),
        limit = h * 3 / 4;
    auto score = [&](int dy) {
      int begin = margin + std::max(0, -dy), end = h - margin - std::max(0, dy),
          count = 0, texture = 0;
      double sum = 0;
      if (end - begin < std::max(20, h / 8))
        return std::numeric_limits<double>::infinity();
      for (int y = begin; y < end; y += std::max(2, h / 180))
        for (int x = w / 8; x < w * 7 / 8; x += 3) {
          int v = ga[static_cast<size_t>(y + dy) * w + x];
          texture += std::abs(v - ga[static_cast<size_t>(y + dy) * w +
                                     std::min(w - 1, x + 2)]) > 8;
          sum += std::abs(v - gb[static_cast<size_t>(y) * w + x]);
          ++count;
        }
      return count > 0 && texture > count / 150
                 ? sum / count
                 : std::numeric_limits<double>::infinity();
    };
    if (score(0) < 1.2)
      return 0;
    int step = std::max(1, h / 300);
    std::vector<std::pair<double, int>> ranked;
    for (int d = -limit; d <= limit; d += step)
      ranked.push_back({score(d), d});
    std::sort(ranked.begin(), ranked.end());
    std::vector<std::pair<double, int>> refined;
    for (size_t n = 0; n < std::min<size_t>(5, ranked.size()); ++n)
      for (int d = std::max(-limit, ranked[n].second - step);
           d <= std::min(limit, ranked[n].second + step); ++d)
        refined.push_back({score(d), d});
    std::sort(refined.begin(), refined.end());
    if (refined.empty() || refined[0].first >= 10)
      return std::nullopt;
    for (const auto &s : refined)
      if (std::abs(s.second - refined[0].second) > std::max(5, step * 2)) {
        if (s.first < refined[0].first + 0.8)
          return std::nullopt;
        break;
      }
    return refined[0].second;
  }
  int Append(const Pixels &p) {
    if (result_.width == 0) {
      if (static_cast<int64_t>(p.width) * p.height > 32000000)
        throw std::runtime_error("Capture exceeds pixel limit");
      reference_ = p;
      result_ = p;
      return p.height;
    }
    auto delta = Offset(reference_, p);
    if (!delta)
      return -1;
    if (*delta <= 0)
      return 0;
    if (result_.height + *delta > 30000 ||
        static_cast<int64_t>(p.width) * (result_.height + *delta) > 32000000)
      throw std::runtime_error(
          "Long screenshot reached size limit; finish and save");
    result_.bgra.insert(result_.bgra.end(),
                        p.bgra.begin() +
                            static_cast<ptrdiff_t>(p.height - *delta) *
                                p.width * 4,
                        p.bgra.end());
    result_.height += *delta;
    reference_ = p;
    return *delta;
  }
  const Pixels &Image() const { return result_; }
};
class GifStream {
  std::ofstream file_;
  int width_, height_, frames_ = 0;
  bool finished_ = false;
  size_t bytes_ = 0;
  std::optional<double> previous_time_, first_time_;
  std::streampos delay_offset_{};
  void Byte(uint8_t b) {
    file_.put(static_cast<char>(b));
    ++bytes_;
  }
  void Word(int n) {
    Byte(static_cast<uint8_t>(n & 255));
    Byte(static_cast<uint8_t>((n >> 8) & 255));
  }

public:
  GifStream(const std::filesystem::path &path, int w, int h)
      : file_(path, std::ios::binary), width_(w), height_(h) {
    if (!file_)
      throw std::runtime_error("Cannot create GIF");
    file_.exceptions(std::ios::badbit | std::ios::failbit);
    file_.write("GIF89a", 6);
    Word(w);
    Word(h);
    Byte(0xF7);
    Byte(0);
    Byte(0);
    for (int i = 0; i < 256; ++i) {
      Byte(static_cast<uint8_t>((i >> 5) * 255 / 7));
      Byte(static_cast<uint8_t>(((i >> 2) & 7) * 255 / 7));
      Byte(static_cast<uint8_t>((i & 3) * 255 / 3));
    }
    Byte(0x21);
    Byte(0xFF);
    Byte(11);
    file_.write("NETSCAPE2.0", 11);
    for (uint8_t b : {3, 1, 0, 0, 0})
      Byte(b);
  }
  void Append(const Pixels &p, std::optional<double> time = std::nullopt) {
    if (finished_ || frames_ >= 900 || bytes_ >= 128000000)
      throw std::runtime_error(
          "GIF reached 60 seconds or 128 MB limit; finish and save");
    if (time && std::isfinite(*time)) {
      if (first_time_ && *time - *first_time_ >= 60)
        throw std::runtime_error("GIF reached 60 seconds; finish and save");
      if (previous_time_) {
        auto end = file_.tellp();
        auto delay = static_cast<int>(std::clamp(
            std::round(*time * 100) - std::round(*previous_time_ * 100), 2.0,
            6000.0));
        file_.seekp(delay_offset_);
        file_.put(static_cast<char>(delay & 255));
        file_.put(static_cast<char>((delay >> 8) & 255));
        file_.seekp(end);
      }
      if (!first_time_)
        first_time_ = time;
      previous_time_ = time;
    }
    for (uint8_t b : {0x21, 0xF9, 4, 0})
      Byte(b);
    delay_offset_ = file_.tellp();
    Word(((frames_ + 1) * 100 + 7) / 15 - (frames_ * 100 + 7) / 15);
    Byte(0);
    Byte(0);
    Byte(0x2C);
    Word(0);
    Word(0);
    Word(width_);
    Word(height_);
    Byte(0);
    Byte(8);
    std::vector<uint8_t> encoded;
    int bits = 0, value = 0;
    auto emit = [&](int code) {
      value |= code << bits;
      bits += 9;
      while (bits >= 8) {
        encoded.push_back(static_cast<uint8_t>(value & 255));
        value >>= 8;
        bits -= 8;
      }
    };
    emit(256);
    for (int y = 0; y < height_; ++y)
      for (int x = 0; x < width_; ++x) {
        int n = y * width_ + x;
        if (n > 0 && n % 200 == 0)
          emit(256);
        auto i = (static_cast<size_t>(y * p.height / height_) * p.width +
                  x * p.width / width_) *
                 4;
        emit((p.bgra[i + 2] & 0xE0) | ((p.bgra[i + 1] >> 3) & 0x1C) |
             (p.bgra[i] >> 6));
      }
    emit(257);
    if (bits > 0)
      encoded.push_back(static_cast<uint8_t>(value & 255));
    for (size_t i = 0; i < encoded.size(); i += 255) {
      auto count = std::min<size_t>(255, encoded.size() - i);
      Byte(static_cast<uint8_t>(count));
      file_.write(reinterpret_cast<char *>(encoded.data() + i),
                  static_cast<std::streamsize>(count));
      bytes_ += count;
    }
    Byte(0);
    ++frames_;
  }
  void Finish() {
    if (finished_)
      return;
    Byte(0x3B);
    file_.close();
    finished_ = true;
    if (frames_ == 0)
      throw std::runtime_error("No GIF frames captured");
  }
};
} // namespace native_capture_kit
