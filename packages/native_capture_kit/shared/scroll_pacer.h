#pragma once
#include <string>

namespace native_capture_kit {

// Paces automatic scrolling against captured stitch height. Chrome smooth-scroll
// produces temporary overlap mismatches, so a single unsettled frame must not
// end the capture. A persistent mismatch after the stitch has already grown
// must also not wait until the 180-second hard limit.
class ScrollPacer {
public:
  enum class Kind { wait, step, stop };
  struct Action {
    Kind kind = Kind::wait;
    std::string reason;
  };

  void Begin(double now) {
    began_ = last_change_ = now;
    sent_ = -1;
    height_ = before_ = still_ = 0;
    mismatch_ = advanced_ = false;
  }

  void Observe(int height, bool mismatch, double now) {
    if (height != height_)
      last_change_ = now;
    height_ = height;
    mismatch_ = mismatch;
  }

  Action Next(double now) {
    if (now - began_ > 180)
      return Stop("已达自动滚动时间上限，保留已截取内容");
    if (height_ == 0)
      return now - began_ > 4 ? Stop("未收到画面，停止自动滚动") : Wait();
    if (sent_ >= 0) {
      if (height_ > before_) {
        if (now - last_change_ < 0.45)
          return Wait();
        // A later frame can keep failing overlap (overlay, clock, blend)
        // after the stitch has already grown. Wait briefly, then continue
        // instead of stalling until the hard time limit.
        if (mismatch_ && now - sent_ < 2.5)
          return Wait();
        still_ = 0;
        advanced_ = true;
      } else {
        // One wheel notch plus Chrome smooth-scroll can exceed the old 1.3s
        // window, especially at Windows DPI scaling.
        if (now - sent_ < 2.2)
          return Wait();
        if (++still_ < 4)
          return Step(now);
        if (mismatch_)
          return Stop("拼接未匹配，已保留已截取内容");
        return Stop(advanced_ ? "已到页面底部，自动滚动完成"
                              : "选区内容未滚动，已保留当前画面");
      }
    }
    return Step(now);
  }

  int height() const { return height_; }
  bool advanced() const { return advanced_; }

private:
  Action Wait() const { return {Kind::wait, {}}; }
  Action Step(double now) {
    before_ = height_;
    sent_ = now;
    return {Kind::step, {}};
  }
  Action Stop(const char *reason) const { return {Kind::stop, reason}; }

  int height_ = 0, before_ = 0, still_ = 0;
  double began_ = 0, last_change_ = 0, sent_ = -1;
  bool mismatch_ = false, advanced_ = false;
};

} // namespace native_capture_kit
