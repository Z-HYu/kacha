#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace native_capture_kit {

inline bool DecodeUtf8(const std::string &text, size_t &index, char32_t &out) {
  if (index >= text.size())
    return false;
  const auto lead = static_cast<unsigned char>(text[index]);
  if (lead < 0x80) {
    out = lead;
    index += 1;
    return true;
  }
  int extra = 0;
  char32_t value = 0;
  if ((lead & 0xE0) == 0xC0) {
    extra = 1;
    value = lead & 0x1F;
  } else if ((lead & 0xF0) == 0xE0) {
    extra = 2;
    value = lead & 0x0F;
  } else if ((lead & 0xF8) == 0xF0) {
    extra = 3;
    value = lead & 0x07;
  } else {
    out = lead;
    index += 1;
    return true;
  }
  if (index + extra >= text.size()) {
    out = lead;
    index += 1;
    return true;
  }
  for (int n = 1; n <= extra; ++n) {
    const auto next = static_cast<unsigned char>(text[index + n]);
    if ((next & 0xC0) != 0x80) {
      out = lead;
      index += 1;
      return true;
    }
    value = (value << 6) | (next & 0x3F);
  }
  out = value;
  index += static_cast<size_t>(extra) + 1;
  return true;
}

inline bool IsCjkCodepoint(char32_t c) {
  return (c >= 0x2E80 && c <= 0x9FFF) || (c >= 0xAC00 && c <= 0xD7AF) ||
         (c >= 0xF900 && c <= 0xFAFF) || (c >= 0xFE30 && c <= 0xFE4F) ||
         (c >= 0xFF00 && c <= 0xFFEF) || (c >= 0x20000 && c <= 0x2FA1F);
}

inline bool FirstCodepoint(const std::string &text, char32_t &out) {
  size_t index = 0;
  return DecodeUtf8(text, index, out);
}

inline bool LastCodepoint(const std::string &text, char32_t &out) {
  if (text.empty())
    return false;
  size_t index = 0, last = 0;
  char32_t current = 0;
  bool any = false;
  while (DecodeUtf8(text, index, current)) {
    last = current;
    any = true;
  }
  if (!any)
    return false;
  out = static_cast<char32_t>(last);
  return true;
}

inline bool IsAsciiSpace(char32_t c) {
  return c == ' ' || c == '\t' || c == '\n' || c == '\r';
}

// Windows OCR emits one word per CJK character. Keep Latin words spaced, but
// do not insert spaces between adjacent CJK characters.
inline bool NeedsOcrSpace(const std::string &previous, const std::string &next) {
  if (previous.empty() || next.empty())
    return false;
  char32_t left = 0, right = 0;
  if (!LastCodepoint(previous, left) || !FirstCodepoint(next, right))
    return true;
  if (IsAsciiSpace(left) || IsAsciiSpace(right))
    return false;
  if (IsCjkCodepoint(left) && IsCjkCodepoint(right))
    return false;
  return true;
}

inline std::string JoinOcrWords(const std::vector<std::string> &words) {
  std::string line;
  std::string previous;
  for (const auto &word : words) {
    if (word.empty())
      continue;
    if (!previous.empty() && NeedsOcrSpace(previous, word))
      line += ' ';
    line += word;
    previous = word;
  }
  return line;
}

inline std::string JoinOcrLines(
    const std::vector<std::vector<std::string>> &lines) {
  std::string text;
  for (size_t i = 0; i < lines.size(); ++i) {
    if (i)
      text += '\n';
    text += JoinOcrWords(lines[i]);
  }
  return text;
}

} // namespace native_capture_kit
