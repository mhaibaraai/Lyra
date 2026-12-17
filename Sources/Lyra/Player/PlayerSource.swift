import Foundation

@MainActor
protocol PlayerSource: AnyObject {
    var onChange: ((PlaybackState) -> Void)? { get set }
    func start()
    func stop()
}
