import Foundation

/// 加入 .common 模式的一次性/重复定时器，菜单展开时也能继续触发。
@MainActor
func scheduleTimer(
    after interval: TimeInterval,
    repeats: Bool = false,
    tolerance: TimeInterval = 0.01,
    _ block: @escaping @MainActor () -> Void
) -> Timer {
    let timer = Timer(timeInterval: interval, repeats: repeats) { _ in
        MainActor.assumeIsolated { block() }
    }
    timer.tolerance = tolerance
    RunLoop.main.add(timer, forMode: .common)
    return timer
}
