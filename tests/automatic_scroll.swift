import Foundation
@main struct AutomaticScrollTests {
  static func main() {
    let p = AutomaticScrollPacer(); p.begin(now: 0)
    precondition(p.next(now: 0.1) == .wait)
    p.observe(height: 700, mismatch: false, now: 0.2)
    precondition(p.next(now: 0.3) == .step)
    precondition(p.next(now: 0.8) == .wait)
    p.observe(height: 860, mismatch: false, now: 0.9)
    precondition(p.next(now: 1.0) == .wait)
    precondition(p.next(now: 1.3) == .step)
    precondition(p.next(now: 2.7) == .step)
    precondition(p.next(now: 4.1) == .step)
    if case .stop(let message) = p.next(now: 5.5) { precondition(message.contains("底部")) }
    else { fatalError("must stop after three unchanged wheel attempts") }
    let blocked = AutomaticScrollPacer(); blocked.begin(now: 0)
    blocked.observe(height: 700, mismatch: false, now: 0)
    precondition(blocked.next(now: 0.1) == .step)
    precondition(blocked.next(now: 1.5) == .step)
    precondition(blocked.next(now: 2.9) == .step)
    if case .stop(let message) = blocked.next(now: 4.3) { precondition(message.contains("未滚动")) }
    else { fatalError("must not claim bottom when the target never scrolled") }
    let missing = AutomaticScrollPacer(); missing.begin(now: 1)
    if case .stop = missing.next(now: 6) {} else { fatalError("must not scroll without frames") }
    let mismatch = AutomaticScrollPacer(); mismatch.begin(now: 0)
    mismatch.observe(height: 600, mismatch: false, now: 0)
    precondition(mismatch.next(now: 0.1) == .step)
    mismatch.observe(height: 600, mismatch: true, now: 0.5)
    if case .stop(let message) = mismatch.next(now: 2) { precondition(message.contains("拼接")) }
    else { fatalError("must stop on unreliable overlap") }
    print("Automatic scroll pacing passed: first frame, settling, bottom detection, mismatch and no-frame timeout")
  }
}
