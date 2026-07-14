import Foundation
import CoreMotion

/// Reads real device step count since midnight using CoreMotion when available.
/// Falls back silently (publishes 0) on Simulator or when unauthorized, so the
/// in-app sprint loop still fully drives progress.
@MainActor
final class StepTracker: ObservableObject {
    @Published private(set) var stepsToday: Int = 0
    @Published private(set) var isAvailable: Bool = CMPedometer.isStepCountingAvailable()

    private let pedometer = CMPedometer()
    private var started = false

    func start(onUpdate: @escaping (Int) -> Void) {
        guard CMPedometer.isStepCountingAvailable(), !started else { return }
        started = true
        let startOfDay = Calendar.current.startOfDay(for: Date())

        pedometer.queryPedometerData(from: startOfDay, to: Date()) { [weak self] data, _ in
            guard let data else { return }
            Task { @MainActor in
                self?.stepsToday = data.numberOfSteps.intValue
                onUpdate(data.numberOfSteps.intValue)
            }
        }

        pedometer.startUpdates(from: startOfDay) { [weak self] data, _ in
            guard let data else { return }
            Task { @MainActor in
                self?.stepsToday = data.numberOfSteps.intValue
                onUpdate(data.numberOfSteps.intValue)
            }
        }
    }

    func stop() {
        guard started else { return }
        pedometer.stopUpdates()
        started = false
    }
}
