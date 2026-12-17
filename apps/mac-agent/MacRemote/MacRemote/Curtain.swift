import AppKit
import ScreenCaptureKit
import SwiftUI

/// MacRemote's own windows that must never be in the picture: the session banner and the curtain.
/// They're left out of each capture by number, because newer versions of macOS no longer honour `sharingType` there.
enum PrivateWindows {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var numbers: Set<CGWindowID> = []

    static func add(_ window: NSWindow) { _ = lock.withLock { numbers.insert(CGWindowID(window.windowNumber)) } }
    static var count: Int { lock.withLock { numbers.count } }
    static func remove(_ window: NSWindow) { _ = lock.withLock { numbers.remove(CGWindowID(window.windowNumber)) } }
    static func among(_ windows: [SCWindow]) -> [SCWindow] {
        let numbers = lock.withLock { numbers }
        return windows.filter { numbers.contains($0.windowID) }
    }
}

/// Privacy Curtain: covers every display while a phone works, so nobody near the Mac can read along.
/// The phone still sees the real screen, and its clicks pass through.
@MainActor
final class Curtain {
    private let state = CurtainState()
    private var windows: [NSWindow] = []
    private var observer: NSObjectProtocol?
    private let testMode: Bool
    private(set) var isDown = false
    /// Leaves new curtain windows out of the picture. Throws if that can't be done.
    var exclude: () async throws -> Void = {}

    init(testMode: Bool) { self.testMode = testMode }

    /// Covers the displays. The windows start all but invisible, so the phone never sees the curtain close.
    func lower(phone: String) async throws {
        state.phone = phone
        guard !isDown else { return try await exclude() }
        isDown = true
        // Test mode must never cover the real screen.
        if testMode { return print("curtain down") }
        do {
            try await cover()
        } catch {
            lift()
            throw error
        }
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) {
            [weak self] _ in Task { @MainActor in if self?.isDown == true { try? await self?.cover() } }
        }
    }

    private func cover() async throws {
        let old = windows
        windows = NSScreen.screens.map { screen in
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            window.backgroundColor = .black
            window.ignoresMouseEvents = true
            window.hasShadow = false
            window.sharingType = .none
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.contentView = NSHostingView(rootView: CurtainView(state: state))
            window.alphaValue = 0.01
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            PrivateWindows.add(window)
            return window
        }
        try await exclude()
        for window in windows { window.alphaValue = 1 }
        close(old)
    }

    func lift() {
        guard isDown else { return }
        isDown = false
        if testMode { return print("curtain up") }
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
        close(windows)
        windows = []
    }

    private func close(_ windows: [NSWindow]) {
        for window in windows {
            PrivateWindows.remove(window)
            window.orderOut(nil)
        }
    }
}

@MainActor
@Observable
final class CurtainState {
    var phone = ""
}

struct CurtainView: View {
    let state: CurtainState

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "eye.slash").font(.system(size: 40, weight: .regular)).foregroundStyle(.white.opacity(0.85))
            Text("\(state.phone) is using this Mac").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
            Text("The screen is hidden for privacy. Press ⌃⌥⌘D to end the session and lock this Mac.")
                .font(.system(size: 15)).foregroundStyle(.white.opacity(0.7))
        }
        .multilineTextAlignment(.center)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .accessibilityElement(children: .combine)
    }
}

/// Locks the Mac, as Lock Screen in the Apple menu does.
enum ScreenLock {
    static var isLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// Asks macOS to lock at once. It has no public call for this, and its ⌃⌘Q shortcut is a different key on some
    /// keyboard layouts.
    @discardableResult
    static func request() -> Bool {
        typealias Lock = @convention(c) () -> Int32
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY),
              let symbol = dlsym(library, "SACLockScreenImmediate") else { return false }
        _ = unsafeBitCast(symbol, to: Lock.self)()
        return true
    }

    /// Returns whether the Mac really locked, within two seconds.
    static func lock() async -> Bool {
        if isLocked { return true }
        guard request() else { return false }
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(100))
            if isLocked { return true }
        }
        return false
    }
}
