import Foundation
import TsuiseKit

/// Everything that interprets a `TrackedParcel` in terms of `TsuiseKit`. Kept in
/// a separate, app-only file so the bare `@Model` in `TrackedParcel.swift` can be
/// compiled into the share extension without pulling in TsuiseKit.
enum DeliveryStage: Int, CaseIterable {
    case received = 0
    case inTransit = 1
    case atHub = 2
    case outForDelivery = 3
    case delivered = 4
}

extension TrackedParcel {
    /// Convenience initializer taking a typed `Carrier`. The stored designated
    /// initializer takes `carrierRaw` so it stays TsuiseKit-free.
    convenience init(
        trackingNumber: String,
        carrier: Carrier,
        nickname: String? = nil,
        notes: String? = nil,
        orderURL: String? = nil
    ) {
        self.init(
            trackingNumber: trackingNumber,
            carrierRaw: carrier.rawValue,
            nickname: nickname,
            notes: notes,
            orderURL: orderURL
        )
    }

    var carrier: Carrier {
        Carrier(rawValue: carrierRaw) ?? .japanPost
    }

    var cachedInfo: TrackingInfo? {
        guard let data = cachedInfoData else { return nil }
        return try? JSONDecoder().decode(TrackingInfo.self, from: data)
    }

    func updateCache(with info: TrackingInfo) {
        cachedInfoData = try? JSONEncoder().encode(info)
        lastRefreshedAt = Date()
    }

    var titleText: String {
        nickname ?? carrier.displayName
    }

    var dateText: String {
        Self.listDateFormatter.string(from: cachedInfo?.events.last?.date ?? addedAt)
    }

    var displayName: String {
        nickname ?? "\(dateText), \(carrier.displayName)"
    }

    /// The status of the latest event — the same line the detail timeline
    /// shows on top. A carrier's own summary (`TrackingInfo.currentStatus`) is
    /// only the fallback: Sagawa's summary header lags its history table (it
    /// still read "宅配BOX利用不可 (日時指定はこちら)" after a 再配達受付 event),
    /// which left the Live Activity and list row a step behind the timeline.
    var currentStatus: String {
        guard let info = cachedInfo else { return "Pending" }
        // A page with no history rows and no header status still decodes,
        // with an empty summary: show Pending rather than a blank line.
        let status = Self.latestStatus(in: info)
        return status.isEmpty ? "Pending" : status
    }

    private static func latestStatus(in info: TrackingInfo) -> String {
        let latest = info.events.last { !$0.status.isEmpty }?.status
        return latest ?? info.currentStatus
    }

    /// Whether the parcel has been delivered. Carriers phrase this
    /// differently — 配達完了 (Yamato/Sagawa), お届け済 / 配達済 / お届け完了
    /// (Japan Post variants), and 引渡完了 (Sagawa hand-off, e.g. after a
    /// 受取先変更) all qualify. Either the latest event or the carrier's own
    /// summary saying so is enough: the two can disagree in both directions.
    var isDelivered: Bool {
        guard let info = cachedInfo else { return false }
        return Self.isDelivered(info)
    }

    private static func isDelivered(_ info: TrackingInfo) -> Bool {
        isDeliveryStatus(latestStatus(in: info)) || isDeliveryStatus(info.currentStatus)
    }

    private static func isDeliveryStatus(_ s: String) -> Bool {
        deliveryMarkers.contains { s.contains($0) }
    }

    /// When the parcel was actually delivered, derived from the cached events.
    /// Returns nil if no delivered event is found.
    var deliveredAt: Date? {
        guard isDelivered else { return nil }
        return cachedInfo?.events.first { Self.isDeliveryStatus($0.status) }?.date
    }

    var orderURLValue: URL? {
        guard let s = orderURL, !s.isEmpty else { return nil }
        return URL(string: s)
    }

    /// Delivery stage index (0–4) for Live Activity progress bar.
    /// 0: Received  1: In Transit  2: At Hub  3: Out for Delivery  4: Delivered
    ///
    /// Taken from the latest event whose status names a stage. A status no
    /// keyword covers (a carrier's new wording) keeps the stage
    /// the parcel had already reached instead of sending the route back to
    /// the start.
    var progressStep: DeliveryStage {
        guard let info = cachedInfo else { return .received }
        // Only `isDelivered` decides the last stop, so the list filter and the
        // Live Activity (which ends on `isDelivered`) never disagree.
        if Self.isDelivered(info) { return .delivered }
        for event in info.events.reversed() {
            if let stage = Self.stage(for: event.status) { return stage }
        }
        return Self.stage(for: info.currentStatus) ?? .received
    }

    /// The stage a single status names, or nil when no keyword covers it.
    /// Never `.delivered` — that comes from `isDelivered` alone.
    private static func stage(for s: String) -> DeliveryStage? {
        // Back at the depot: taken back (持戻 / ご不在のため持ち戻り), holds
        // (保管中), reschedules (日時変更/依頼受付/再配達) and investigation
        // (調査中). Checked before the door-step markers below, since these
        // statuses often also say ご不在 (ご不在のため保管中).
        if ["持戻", "持ち戻", "持ち帰", "保管中", "日時変更", "依頼受付",
            "再配達", "調査中", "受取場所"].contains(where: { s.contains($0) }) {
            return .atHub
        }
        // Out for delivery, including an attempt that failed at the door
        // (ご不在, 宅配BOX利用不可): the parcel is still with the driver.
        if ["持ち出し中", "配達中", "ご不在", "利用不可"].contains(where: { s.contains($0) }) {
            return .outForDelivery
        }
        if ["到着", "支店", "営業所", "作業店", "センター", "配達店"].contains(where: { s.contains($0) }) {
            return .atHub
        }
        if ["輸送中", "幹線", "発送", "積み込み"].contains(where: { s.contains($0) }) { return .inTransit }
        if ["集荷", "引受", "荷物受付"].contains(where: { s.contains($0) }) { return .received }
        return nil
    }

    private static let deliveryMarkers = ["配達完了", "お届け済", "お届け完了", "配達済", "引渡完了"]

    private static let listDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Tokyo")
        f.dateFormat = "yyyy/MM/dd"
        return f
    }()
}
