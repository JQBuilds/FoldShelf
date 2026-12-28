import CoreGraphics
import Foundation

/// Configurable sensitivity presets for the shake-while-dragging shelf trigger.
enum ShakeSensitivity: String, Codable, CaseIterable, Equatable, Sendable {
    case low
    case medium
    case high

    struct Parameters: Sendable {
        /// Minimum directional reversals required within `window`.
        var requiredReversals: Int
        /// Minimum single-stroke displacement (in screen points) before a direction flip counts.
        var minStrokeDistance: CGFloat
        /// Opposite movement (in points) required to confirm a genuine direction reversal (filters micro-jitter).
        var reversalConfirmDistance: CGFloat
        /// Sliding time window in which reversals must occur.
        var window: Duration
        /// Minimum total displacement across the qualifying reversals.
        var minTotalAmplitude: CGFloat
        /// Minimum average speed (points / second) across the qualifying reversals (filters slow hesitation).
        var minAverageSpeed: CGFloat
        /// Minimum cooldown between successive triggers.
        var cooldown: Duration
    }

    var parameters: Parameters {
        switch self {
        case .high:
            Parameters(
                requiredReversals: 3,
                minStrokeDistance: 22,
                reversalConfirmDistance: 8,
                window: .milliseconds(750),
                minTotalAmplitude: 90,
                minAverageSpeed: 320,
                cooldown: .milliseconds(1100)
            )
        case .medium:
            Parameters(
                requiredReversals: 4,
                minStrokeDistance: 32,
                reversalConfirmDistance: 10,
                window: .milliseconds(680),
                minTotalAmplitude: 160,
                minAverageSpeed: 460,
                cooldown: .milliseconds(1200)
            )
        case .low:
            Parameters(
                requiredReversals: 5,
                minStrokeDistance: 46,
                reversalConfirmDistance: 14,
                window: .milliseconds(600),
                minTotalAmplitude: 260,
                minAverageSpeed: 640,
                cooldown: .milliseconds(1300)
            )
        }
    }
}

/// What happens when files are dropped onto the menu-bar icon.
enum MenuBarDropBehavior: String, Codable, CaseIterable, Equatable, Sendable {
    /// Add to the most recently used open shelf if one exists; otherwise create a new shelf.
    case addToRecentOrNew
    /// Always create a fresh shelf near the menu bar.
    case newShelf
}

/// Pure routing decision for menu-bar icon drops (holding Option temporarily flips the default mode).
enum MenuBarDropAction: Equatable, Sendable {
    case createNewShelf
    case addToRecentShelf
}

enum MenuBarDropRouter {
    static func action(
        hasOpenShelves: Bool,
        behavior: MenuBarDropBehavior,
        optionHeld: Bool
    ) -> MenuBarDropAction {
        let effective: MenuBarDropBehavior
        if optionHeld {
            effective = (behavior == .newShelf) ? .addToRecentOrNew : .newShelf
        } else {
            effective = behavior
        }
        switch effective {
        case .newShelf:
            return .createNewShelf
        case .addToRecentOrNew:
            return hasOpenShelves ? .addToRecentShelf : .createNewShelf
        }
    }
}

/// Matches frontmost app bundle identifiers against the user's shake-excluded app list.
enum ShakeExclusionMatcher {
    static func isExcluded(frontmostBundleID: String?, excludedBundleIDs: [String]) -> Bool {
        guard let current = frontmostBundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !current.isEmpty
        else { return false }
        return excludedBundleIDs.contains { candidate in
            candidate.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == current
        }
    }
}

/// Pure pointer-motion state machine that detects deliberate back-and-forth shaking
/// while dragging files, while rejecting straight drags, smooth curves, slow pauses,
/// and small trackpad tremors.
struct ShakeDetector: Sendable {
    private struct Reversal: Sendable {
        var time: ContinuousClock.Instant
        var amplitude: CGFloat
    }

    private struct AxisState: Sendable {
        var direction: Int = 0
        var strokeTravel: CGFloat = 0
        var oppositeTravel: CGFloat = 0
        var reversals: [Reversal] = []

        mutating func update(delta: CGFloat, at now: ContinuousClock.Instant, params: ShakeSensitivity.Parameters) {
            guard abs(delta) >= 1.5 else { return }
            let stepDir = delta > 0 ? 1 : -1

            if direction == 0 {
                direction = stepDir
                strokeTravel = abs(delta)
                oppositeTravel = 0
            } else if stepDir == direction {
                strokeTravel += abs(delta)
                oppositeTravel = 0
            } else {
                oppositeTravel += abs(delta)
                if oppositeTravel >= params.reversalConfirmDistance {
                    if strokeTravel >= params.minStrokeDistance {
                        reversals.append(Reversal(time: now, amplitude: strokeTravel))
                    }
                    direction = stepDir
                    strokeTravel = oppositeTravel
                    oppositeTravel = 0
                }
            }
            reversals.removeAll { $0.time.duration(to: now) > params.window }
        }

        func qualifies(at now: ContinuousClock.Instant, params: ShakeSensitivity.Parameters) -> Bool {
            let recent = reversals.filter { $0.time.duration(to: now) <= params.window }
            guard recent.count >= params.requiredReversals,
                  let first = recent.first,
                  let last = recent.last
            else { return false }

            let totalAmplitude = recent.reduce(CGFloat(0)) { $0 + $1.amplitude }
            guard totalAmplitude >= params.minTotalAmplitude else { return false }

            let span = durationSeconds(first.time.duration(to: last.time))
            let effectiveSpan = max(span, 0.08)
            let avgSpeed = totalAmplitude / CGFloat(effectiveSpan)
            return avgSpeed >= params.minAverageSpeed
        }

        mutating func clear() {
            direction = 0
            strokeTravel = 0
            oppositeTravel = 0
            reversals.removeAll()
        }
    }

    var sensitivity: ShakeSensitivity
    private var lastPoint: CGPoint?
    private var lastTriggeredAt: ContinuousClock.Instant?
    private var xAxis = AxisState()
    private var yAxis = AxisState()

    init(sensitivity: ShakeSensitivity = .medium) {
        self.sensitivity = sensitivity
    }

    /// Feeds one pointer sample during an active file drag. Returns `true` the moment a shake triggers.
    mutating func update(point: CGPoint, at now: ContinuousClock.Instant) -> Bool {
        let params = sensitivity.parameters
        if let lastTriggeredAt, lastTriggeredAt.duration(to: now) < params.cooldown {
            lastPoint = point
            return false
        }
        guard let previous = lastPoint else {
            lastPoint = point
            return false
        }
        lastPoint = point

        xAxis.update(delta: point.x - previous.x, at: now, params: params)
        yAxis.update(delta: point.y - previous.y, at: now, params: params)

        if xAxis.qualifies(at: now, params: params) || yAxis.qualifies(at: now, params: params) {
            lastTriggeredAt = now
            xAxis.clear()
            yAxis.clear()
            return true
        }
        return false
    }

    /// Resets per-drag trajectory state between drags.
    mutating func reset() {
        lastPoint = nil
        xAxis.clear()
        yAxis.clear()
    }

    private static func durationSeconds(_ duration: Duration) -> Double {
        let (sec, atto) = duration.components
        return Double(sec) + Double(atto) / 1e18
    }
}
