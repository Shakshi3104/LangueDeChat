import ActivityKit
import Foundation
import TsuiseKit

@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    private init() {}

    func start(for parcel: TrackedParcel) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let attributes = ParcelActivityAttributes(
            trackingNumber: parcel.trackingNumber,
            carrierName: parcel.carrier.displayName,
            parcelTitle: parcel.titleText
        )
        let state = ParcelActivityAttributes.ContentState(
            status: parcel.currentStatus,
            isDelivered: parcel.isDelivered,
            progressStep: parcel.progressStep.rawValue,
            lastUpdated: Date()
        )
        _ = try? Activity.request(
            attributes: attributes,
            content: ActivityContent(state: state, staleDate: nil)
        )
    }

    /// Start a Live Activity for any in-progress parcel that has fetched data but
    /// no running activity yet — e.g. one added from the share extension, which
    /// inserts the parcel straight into the shared store and never calls `start`,
    /// or one whose activity iOS ended after its 8-hour limit.
    /// Idempotent: parcels that already have an activity or aren't yet fetched
    /// are skipped.
    func ensureStarted(for parcels: [TrackedParcel]) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let activities = Activity<ParcelActivityAttributes>.activities
        let running = Set(
            activities
                .filter { $0.activityState == .active }
                .map { $0.attributes.trackingNumber }
        )
        var restarted = Set<String>()
        for parcel in parcels
        where parcel.cachedInfo != nil && !parcel.isDelivered
            && !running.contains(parcel.trackingNumber) {
            start(for: parcel)
            restarted.insert(parcel.trackingNumber)
        }
        // iOS ends an activity after 8 hours but leaves its last content on the
        // Lock Screen for up to 4 more. An ended activity can't be updated, so
        // take that stale card down — otherwise the old status sits next to the
        // new activity. Done after every `start` so no await falls between
        // reading `running` and starting, which keeps overlapping calls (launch
        // `.task` + scenePhase) from starting the same parcel twice.
        for leftover in activities
        where leftover.activityState != .active
            && restarted.contains(leftover.attributes.trackingNumber) {
            await leftover.end(nil, dismissalPolicy: .immediate)
        }
    }

    func update(_ parcel: TrackedParcel) async {
        for activity in Activity<ParcelActivityAttributes>.activities {
            guard activity.activityState == .active,
                  activity.attributes.trackingNumber == parcel.trackingNumber else { continue }
            await sync(activity, to: parcel)
        }
    }

    /// Syncs every running Live Activity to the current *cached* parcel state
    /// without hitting the network. Ends activities for delivered parcels
    /// (and orphaned ones whose parcel was removed) and refreshes in-progress
    /// ones. Call this on foreground so a stale activity is corrected even when
    /// the refresh that observed delivery ran in the background and its
    /// `end`/`update` never took effect (iOS throttles background updates).
    func reconcile(with parcels: [TrackedParcel]) async {
        let byTracking = Dictionary(
            parcels.map { ($0.trackingNumber, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for activity in Activity<ParcelActivityAttributes>.activities {
            // Only touch live activities so we don't reset the dismissal
            // timer on ones already ended.
            guard activity.activityState == .active else { continue }

            guard let parcel = byTracking[activity.attributes.trackingNumber] else {
                await activity.end(nil, dismissalPolicy: .immediate)
                continue
            }

            await sync(activity, to: parcel)
        }
    }

    /// Pushes `parcel`'s current cached state onto `activity`: delivered parcels
    /// end the activity and leave "Delivered" up for 10 minutes — long enough
    /// to see it land, short enough not to clutter the Lock Screen — and in-progress
    /// ones update in place. Shared by `update(_:)` (after a fetch) and `reconcile(with:)`
    /// (from cache on foreground) so the two paths can't drift apart.
    private func sync(_ activity: Activity<ParcelActivityAttributes>, to parcel: TrackedParcel) async {
        let state = ParcelActivityAttributes.ContentState(
            status: parcel.currentStatus,
            isDelivered: parcel.isDelivered,
            progressStep: parcel.progressStep.rawValue,
            lastUpdated: parcel.lastRefreshedAt ?? Date()
        )
        let content = ActivityContent(state: state, staleDate: nil)

        if parcel.isDelivered {
            await activity.end(content, dismissalPolicy: .after(.now.addingTimeInterval(10 * 60)))
        } else {
            await activity.update(content)
        }
    }
}
