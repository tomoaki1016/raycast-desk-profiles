import AppKit
import ApplicationServices
import CryptoKit
import Darwin

private struct Failure: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}

private enum Profile: String {
    case a, b

    init?(argument: String) {
        switch argument {
        case "a", "work": self = .a
        case "b", "home": self = .b
        default: return nil
        }
    }

    var label: String { "配置 \(rawValue.uppercased())" }

    // Keep using the files created by earlier versions.
    var filename: String { self == .a ? "work.json" : "home.json" }
}

private struct LiveWindow {
    let app: String
    let application: AXUIElement
    let element: AXUIElement
    let identity: WindowIdentity
    let bounds: CGRect
}

private typealias GetWindowNumber = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

// Resolve the private AX-to-WindowServer lookup at runtime so title matching
// still works on macOS versions where this symbol is unavailable.
private let getWindowNumber: GetWindowNumber? = {
    guard let handle = dlopen(nil, RTLD_LAZY) else { return nil }
    defer { dlclose(handle) }
    guard let symbol = dlsym(handle, "_AXUIElementGetWindow") else { return nil }
    return unsafeBitCast(symbol, to: GetWindowNumber.self)
}()

private func attachedDisplays() -> [Display] {
    NSScreen.screens.compactMap { screen in
        let screenNumber = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[screenNumber] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value) else { return nil }

        let id = number.uint32Value
        let bounds = CGDisplayBounds(id)
        let frame = screen.frame
        let visible = screen.visibleFrame
        guard visible.width > 0, visible.height > 0 else { return nil }

        // AppKit's local Y axis points up. Accessibility uses the same top-left origin as CGDisplayBounds.
        let visibleBounds = CGRect(
            x: bounds.minX + visible.minX - frame.minX,
            y: bounds.minY + frame.maxY - visible.maxY,
            width: visible.width,
            height: visible.height
        )
        let model = CGDisplayIsBuiltin(id) != 0 ? "built-in"
            : "\(CGDisplayVendorNumber(id)):\(CGDisplayModelNumber(id)):\(screen.localizedName)"
        return Display(
            uuid: CFUUIDCreateString(nil, uuid.takeRetainedValue()) as String,
            model: model,
            name: screen.localizedName,
            bounds: bounds,
            visibleBounds: visibleBounds
        )
    }
}

private func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
}

private func geometry(_ element: AXUIElement) -> CGRect? {
    guard let rawPosition = read(element, kAXPositionAttribute), CFGetTypeID(rawPosition) == AXValueGetTypeID(),
          let rawSize = read(element, kAXSizeAttribute), CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }

    var position = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(rawPosition as! AXValue, .cgPoint, &position),
          AXValueGetValue(rawSize as! AXValue, .cgSize, &size),
          position.x.isFinite, position.y.isFinite, size.width.isFinite, size.height.isFinite,
          size.width > 0, size.height > 0 else { return nil }
    return CGRect(origin: position, size: size)
}

private func writable(_ element: AXUIElement, _ key: String) -> Bool {
    var result = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(element, key as CFString, &result) == .success && result.boolValue
}

private func digest(_ value: CFTypeRef?) -> String? {
    guard let text = value as? String, !text.isEmpty else { return nil }
    return Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString()
}

private func windowInstance(_ element: AXUIElement, of application: NSRunningApplication) -> WindowInstance? {
    var number = kCGNullWindowID
    guard let getWindowNumber, let launchDate = application.launchDate,
          getWindowNumber(element, &number) == .success, number != kCGNullWindowID else { return nil }
    return WindowInstance(number: number, pid: application.processIdentifier, launchDate: launchDate)
}

private func liveWindows(onlyApps: Set<String>? = nil) -> [LiveWindow] {
    var windows: [LiveWindow] = []
    for application in NSWorkspace.shared.runningApplications {
        guard application.activationPolicy == .regular, !application.isHidden,
              let app = application.bundleIdentifier, app != "com.raycast.macos",
              onlyApps?.contains(app) ?? true else { continue }
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.5)
        guard let elements = read(appElement, kAXWindowsAttribute) as? [AXUIElement] else { continue }

        for element in elements {
            guard read(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                  read(element, kAXMinimizedAttribute) as? Bool != true,
                  read(element, "AXFullScreen") as? Bool != true,
                  writable(element, kAXPositionAttribute), writable(element, kAXSizeAttribute),
                  let bounds = geometry(element) else { continue }
            windows.append(LiveWindow(
                app: app,
                application: appElement,
                element: element,
                identity: WindowIdentity(
                    instance: windowInstance(element, of: application),
                    identifier: digest(read(element, kAXIdentifierAttribute)),
                    title: digest(read(element, kAXTitleAttribute))
                ),
                bounds: bounds
            ))
        }
    }
    return windows
}

private func place(_ window: LiveWindow, in target: CGRect) -> Bool {
    var origin = target.origin
    var dimensions = target.size
    guard let position = AXValueCreate(.cgPoint, &origin), let size = AXValueCreate(.cgSize, &dimensions) else {
        return false
    }
    let positionKey = kAXPositionAttribute as CFString
    let sizeKey = kAXSizeAttribute as CFString

    // Enhanced UI can animate individual writes, making a move overlap its resize.
    let enhancedUI = "AXEnhancedUserInterface"
    let restoreEnhancedUI: Bool
    if read(window.application, enhancedUI) as? Bool == true {
        restoreEnhancedUI = AXUIElementSetAttributeValue(window.application, enhancedUI as CFString, kCFBooleanFalse) == .success
    } else {
        restoreEnhancedUI = false
    }
    defer {
        if restoreEnhancedUI {
            AXUIElementSetAttributeValue(window.application, enhancedUI as CFString, kCFBooleanTrue)
        }
    }

    for _ in 0..<2 {
        // Shrink before moving if necessary, then retry the size on the destination display.
        AXUIElementSetAttributeValue(window.element, sizeKey, size)
        AXUIElementSetAttributeValue(window.element, positionKey, position)
        AXUIElementSetAttributeValue(window.element, sizeKey, size)
        for check in 0..<5 {
            if check > 0 { Thread.sleep(forTimeInterval: 0.05) }
            if geometry(window.element)?.isNear(target) == true { return true }
        }
    }
    return false
}

private func save(_ profile: Profile, to url: URL, displays: [Display]) throws {
    guard displays.filter({ $0.model != "built-in" }).count >= 2 else {
        throw Failure("外部モニターを2台接続してから、\(profile.label) を保存してください。")
    }
    let windows: [SavedWindow] = liveWindows().compactMap { window in
        guard let index = displayIndex(for: window.bounds, among: displays) else { return nil }
        return SavedWindow(
            app: window.app, identity: window.identity, display: index,
            relativeBounds: window.bounds.relative(to: displays[index].visibleBounds)
        )
    }
    guard !windows.isEmpty else { throw Failure("保存できる通常サイズのウインドウがありません。") }
    guard attachedDisplays() == displays else { throw Failure("画面の接続が変わりました。接続が落ち着いてから保存してください。") }

    let layout = Layout(displays: displays, windows: windows)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(layout).write(to: url, options: .atomic)
    print("\(profile.label) を保存しました（\(displays.count)画面・\(windows.count)ウインドウ）。")
}

private func restore(_ profile: Profile, from url: URL, displays: [Display]) throws {
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw Failure("\(profile.label) の保存データがありません。先に保存コマンドを実行してください。")
    }
    let layout = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: url))
    guard layout.version == 1,
          layout.windows.allSatisfy({ layout.displays.indices.contains($0.display) }) else {
        throw Failure("\(profile.label) の保存データを読み込めません。")
    }

    let matches = matchDisplays(layout.displays, to: displays)
    let used = Set(layout.windows.map(\.display))
    let missing = layout.displays.indices.filter { index in
        matches[index] == nil && (layout.displays[index].model != "built-in" || used.contains(index))
    }.map { layout.displays[$0].name }
    guard missing.isEmpty else { throw Failure("\(profile.label) の画面が見つかりません（\(missing.joined(separator: "、"))）。") }

    let savedByApp = Dictionary(grouping: layout.windows, by: \.app)
    let liveByApp = Dictionary(grouping: liveWindows(onlyApps: Set(savedByApp.keys)), by: \.app)
    var restored = 0
    var alreadyPlaced = 0
    var notFound = 0
    var failed = 0
    for (app, savedWindows) in savedByApp.sorted(by: { $0.key < $1.key }) {
        let live = liveByApp[app] ?? []
        let windows = matchWindows(savedWindows.map(\.identity), to: live.map(\.identity))
        notFound += savedWindows.count - windows.count
        for (old, new) in windows.sorted(by: { $0.key < $1.key }) {
            guard attachedDisplays() == displays else {
                throw Failure("画面の接続が変わり、\(restored)件を復元した時点で中断しました。")
            }
            let window = savedWindows[old]
            guard let screen = matches[window.display] else { continue }
            let target = window.relativeBounds.placed(
                in: displays[screen].visibleBounds,
                savedArea: layout.displays[window.display].visibleBounds
            )
            if live[new].bounds.isNear(target) {
                alreadyPlaced += 1
            } else if place(live[new], in: target) {
                restored += 1
            } else {
                failed += 1
            }
        }
    }

    let result = "\(profile.label) の復元結果（\(restored)件変更・\(alreadyPlaced)件配置済み・\(notFound)件未検出・\(failed)件未反映）。"
    guard restored + alreadyPlaced > 0 else { throw Failure(result) }
    print(result)
}

private func run() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    let usage = "window-layout <save|restore> <a|b>"
    if args == ["--help"] {
        print("\(usage)\nwindow-layout status")
        return
    }
    if args == ["status"] {
        let names = attachedDisplays().map(\.name)
        let details = names.isEmpty ? "" : "（\(names.joined(separator: "、"))）"
        print("画面 \(names.count)台\(details)／アクセシビリティ \(AXIsProcessTrusted() ? "許可済み" : "未許可")")
        return
    }
    guard args.count == 2, ["save", "restore"].contains(args[0]), let profile = Profile(argument: args[1]) else {
        throw Failure("使い方\n\(usage)")
    }
    let displays = attachedDisplays()
    guard !displays.isEmpty else { throw Failure("画面にアクセスできません。ログイン中の Raycast から実行してください。") }
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    guard AXIsProcessTrustedWithOptions(options) else {
        throw Failure("システム設定 → プライバシーとセキュリティ → アクセシビリティで実行元（通常は Raycast）を許可してください。")
    }

    _ = umask(0o077)
    let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Raycast Window Layouts", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let lock = open(directory.appendingPathComponent(".lock").path, O_CREAT | O_RDWR, 0o600)
    guard lock >= 0 else { throw Failure("配置の保存先を開けませんでした。") }
    defer { close(lock) }
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure("別の保存または復元が進行中です。") }

    let url = directory.appendingPathComponent(profile.filename)
    if args[0] == "save" {
        try save(profile, to: url, displays: displays)
    } else {
        try restore(profile, from: url, displays: displays)
    }
}

do {
    try run()
} catch {
    print(error.localizedDescription)
    exit(EXIT_FAILURE)
}
