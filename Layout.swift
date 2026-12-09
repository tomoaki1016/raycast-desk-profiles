import CoreGraphics
import Foundation

struct Display: Codable, Equatable {
    let uuid: String
    let model: String
    let name: String
    let bounds: CGRect
    let visibleBounds: CGRect
}

struct WindowInstance: Codable, Equatable {
    let number: CGWindowID
    let pid: Int32
    let launchDate: Date
}

struct WindowIdentity: Codable {
    let instance: WindowInstance?
    let identifier: String?
    let title: String?
}

struct SavedWindow: Codable {
    let app: String
    let identity: WindowIdentity
    let display: Int
    let relativeBounds: CGRect
}

struct Layout: Codable {
    var version = 1
    let displays: [Display]
    let windows: [SavedWindow]
}

extension CGRect {
    func relative(to area: CGRect) -> CGRect {
        CGRect(
            x: (minX - area.minX) / area.width,
            y: (minY - area.minY) / area.height,
            width: width / area.width,
            height: height / area.height
        )
    }

    func placed(in area: CGRect, savedArea: CGRect) -> CGRect {
        let frame = CGRect(
            x: area.minX + minX * area.width,
            y: area.minY + minY * area.height,
            width: width * area.width,
            height: height * area.height
        )
        // Keep the original geometry on a same-sized work area, including windows
        // intentionally extending past an edge.
        guard area.size != savedArea.size else { return frame }

        let width = min(max(1, frame.width), area.width)
        let height = min(max(1, frame.height), area.height)
        return CGRect(
            x: min(max(area.minX, frame.minX), area.maxX - width),
            y: min(max(area.minY, frame.minY), area.maxY - height),
            width: width,
            height: height
        ).integral
    }

    func isNear(_ other: CGRect, tolerance: CGFloat = 3) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}

func displayIndex(for window: CGRect, among displays: [Display]) -> Int? {
    let intersections = displays.map { window.intersection($0.bounds) }
    return intersections.indices.filter { !intersections[$0].isEmpty }.max {
        intersections[$0].width * intersections[$0].height
            < intersections[$1].width * intersections[$1].height
    }
}

func matchDisplays(_ saved: [Display], to live: [Display]) -> [Int: Int] {
    var matches: [Int: Int] = [:]
    var remaining = Set(live.indices)

    for index in saved.indices {
        let candidates = remaining.filter { live[$0].uuid == saved[index].uuid }
        if candidates.count == 1, let match = candidates.first {
            matches[index] = match
            remaining.remove(match)
        }
    }

    let unmatched = saved.indices.filter { matches[$0] == nil }
    let byModel = Dictionary(grouping: unmatched) { saved[$0].model }
    for (model, oldIndices) in byModel {
        let candidates = remaining.filter { live[$0].model == model }
        guard candidates.count == oldIndices.count else { continue }
        let oldInOrder = oldIndices.sorted { displayComesBefore(saved[$0], saved[$1]) }
        let newInOrder = candidates.sorted { displayComesBefore(live[$0], live[$1]) }
        for (old, new) in zip(oldInOrder, newInOrder) {
            matches[old] = new
            remaining.remove(new)
        }
    }
    return matches
}

private func displayComesBefore(_ lhs: Display, _ rhs: Display) -> Bool {
    (lhs.bounds.minX, lhs.bounds.minY, lhs.uuid) < (rhs.bounds.minX, rhs.bounds.minY, rhs.uuid)
}

func matchWindows(_ saved: [WindowIdentity], to live: [WindowIdentity]) -> [Int: Int] {
    var matches: [Int: Int] = [:]
    var remaining = Set(live.indices)

    func match<Value: Equatable>(_ key: KeyPath<WindowIdentity, Value?>) {
        let unmatched = saved.indices.filter { matches[$0] == nil }
        for index in unmatched {
            guard let value = saved[index][keyPath: key],
                  unmatched.filter({ saved[$0][keyPath: key] == value }).count == 1 else { continue }
            let candidates = remaining.filter { live[$0][keyPath: key] == value }
            if candidates.count == 1, let match = candidates.first {
                matches[index] = match
                remaining.remove(match)
            }
        }
    }

    match(\.instance)
    match(\.identifier)
    match(\.title)

    let unmatched = saved.indices.filter { matches[$0] == nil }
    if unmatched.count == 1, remaining.count == 1,
       let old = unmatched.first, let new = remaining.first {
        matches[old] = new
    }
    return matches
}
