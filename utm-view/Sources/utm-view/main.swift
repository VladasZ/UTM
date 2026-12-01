import AppKit
import Carbon.HIToolbox
import CocoaSpiceNoUsb
import CocoaSpiceRenderer
import MetalKit

/// Shows the guest screen and hands its keyboard and mouse events to the viewer.
final class GuestView: MTKView {
    weak var viewer: Viewer?

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        let options: NSTrackingArea.Options = [.mouseMoved, .activeInKeyWindow, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: bounds, options: options, owner: self))
    }

    override func keyDown(with event: NSEvent) { viewer?.key(.press, event) }
    override func keyUp(with event: NSEvent) { viewer?.key(.release, event) }
    override func flagsChanged(with event: NSEvent) { viewer?.modifier(event) }

    override func mouseMoved(with event: NSEvent) { viewer?.pointer(event) }
    override func mouseDragged(with event: NSEvent) { viewer?.pointer(event) }
    override func rightMouseDragged(with event: NSEvent) { viewer?.pointer(event) }
    override func otherMouseDragged(with event: NSEvent) { viewer?.pointer(event) }

    override func mouseDown(with event: NSEvent) { viewer?.button(.left, pressed: true, event) }
    override func mouseUp(with event: NSEvent) { viewer?.button(.left, pressed: false, event) }
    override func rightMouseDown(with event: NSEvent) { viewer?.button(.right, pressed: true, event) }
    override func rightMouseUp(with event: NSEvent) { viewer?.button(.right, pressed: false, event) }
    override func otherMouseDown(with event: NSEvent) { viewer?.button(.middle, pressed: true, event) }
    override func otherMouseUp(with event: NSEvent) { viewer?.button(.middle, pressed: false, event) }

    override func scrollWheel(with event: NSEvent) { viewer?.scroll(event) }
}

final class Viewer: NSObject, NSApplicationDelegate, NSWindowDelegate, CSConnectionDelegate {
    private let window: NSWindow
    private let view: GuestView
    private let renderer: CSMetalRenderer
    private let connection: CSConnection
    private var display: CSDisplay?
    private var input: CSInput?
    private var shownSize = CGSize.zero
    private var buttons: CSInputButton = []
    private var heldModifiers: Set<UInt16> = []

    init(socket: URL, device: MTLDevice) {
        let frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        view = GuestView(frame: frame, device: device)
        renderer = CSMetalRenderer(metalKitView: view)
        window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        connection = CSConnection(unixSocketFile: socket)
        super.init()
        view.delegate = renderer
        view.viewer = self
        window.title = "utm-view"
        window.contentView = view
        window.delegate = self
        connection.delegate = self
        connection.audioEnabled = false
    }

    // MARK: - App

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let item = NSMenuItem()
        item.submenu = NSMenu()
        item.submenu?.addItem(
            withTitle: "Quit utm-view", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        menu.addItem(item)
        NSApp.mainMenu = menu

        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        if !connection.connect() {
            fail("could not start the connection to the VM")
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        connection.disconnect()
        CSMain.shared.spiceStop()
    }

    func windowDidResize(_ notification: Notification) { updateScale() }

    func windowDidChangeBackingProperties(_ notification: Notification) { updateScale() }

    // A key that stays down in the guest after the window lost the keyboard keeps typing there.
    func windowDidResignKey(_ notification: Notification) {
        input?.releaseKeys()
        heldModifiers.removeAll()
    }

    private func fail(_ message: String) {
        FileHandle.standardError.write(Data("utm-view: \(message)\n".utf8))
        NSApp.terminate(nil)
    }

    // MARK: - Screen

    /// 1 guest pixel is 1 real pixel of the screen at first, a stretched pixel looks blurred.
    /// The window can be resized after that.
    private func fit(to size: CGSize) {
        guard size != .zero, size != shownSize else { return }
        shownSize = size
        print("utm-view: guest screen \(Int(size.width))x\(Int(size.height))")
        fflush(stdout)
        let scale = window.screen?.backingScaleFactor ?? window.backingScaleFactor
        var content = CGSize(width: size.width / scale, height: size.height / scale)
        if let visible = window.screen?.visibleFrame.size {
            let shrink = min(1, visible.width / content.width, (visible.height - 40) / content.height)
            content = CGSize(width: content.width * shrink, height: content.height * shrink)
        }
        window.contentAspectRatio = size
        window.setContentSize(content)
        window.center()
        updateScale()
    }

    private func updateScale() {
        guard shownSize.width > 0 else { return }
        renderer.viewportScale = view.drawableSize.width / shownSize.width
    }

    // MARK: - Input

    func pointer(_ event: NSEvent) {
        guard let input, let display else { return }
        if input.serverModeCursor {
            input.requestMouseMode(false)
            return
        }
        let at = view.convert(event.locationInWindow, from: nil)
        let scale = window.backingScaleFactor / renderer.viewportScale
        let point = CGPoint(x: at.x * scale, y: (view.bounds.height - at.y) * scale)
        input.sendMousePosition(buttons, absolutePoint: point, forMonitorID: display.monitorID)
        display.cursor?.move(to: point)
    }

    func button(_ button: CSInputButton, pressed: Bool, _ event: NSEvent) {
        pointer(event)
        if pressed {
            buttons.insert(button)
        } else {
            buttons.remove(button)
        }
        input?.sendMouseButton(button, mask: buttons, pressed: pressed)
    }

    func scroll(_ event: NSEvent) {
        input?.sendMouseScroll(.smooth, buttonMask: buttons, dy: event.scrollingDeltaY)
    }

    private func send(_ type: CSInputKey, keyCode: UInt16) {
        guard let codes = KeyCodeMap.keyCodeToScanCodes[Int(keyCode)] else { return }
        let down = Int32(codes.down)
        // An extended key has the prefix E0, and spice takes that as bit 8.
        let code = (down & 0xFF00) == 0xE000 ? 0x100 | (down & 0xFF) : down
        input?.send(type, code: code)
    }

    func key(_ type: CSInputKey, _ event: NSEvent) {
        // The guest repeats a held key itself.
        if type == .press && event.isARepeat { return }
        send(type, keyCode: event.keyCode)
    }

    /// macOS reports a modifier only as a change, so the key that changed is toggled.
    func modifier(_ event: NSEvent) {
        let code = event.keyCode
        if code == UInt16(kVK_CapsLock) {
            send(.press, keyCode: code)
            send(.release, keyCode: code)
        } else if heldModifiers.remove(code) != nil {
            send(.release, keyCode: code)
        } else {
            heldModifiers.insert(code)
            send(.press, keyCode: code)
        }
    }

    // MARK: - CSConnectionDelegate, called on the thread of spice

    func spiceConnected(_ connection: CSConnection) {}

    func spiceDisconnected(_ connection: CSConnection) {
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    func spiceError(_ connection: CSConnection, code: CSConnectionError, message: String?) {
        DispatchQueue.main.async { self.fail(message ?? "connection error \(code.rawValue)") }
    }

    func spiceDisplayCreated(_ connection: CSConnection, display: CSDisplay) {
        DispatchQueue.main.async {
            guard self.display == nil, display.isPrimaryDisplay else { return }
            self.display = display
            display.addRenderer(self.renderer)
            self.fit(to: display.displaySize)
        }
    }

    func spiceDisplayUpdated(_ connection: CSConnection, display: CSDisplay) {
        DispatchQueue.main.async {
            guard display == self.display else { return }
            self.fit(to: display.displaySize)
        }
    }

    func spiceDisplayDestroyed(_ connection: CSConnection, display: CSDisplay) {
        DispatchQueue.main.async {
            guard display == self.display else { return }
            self.display = nil
        }
    }

    func spiceInputAvailable(_ connection: CSConnection, input: CSInput) {
        DispatchQueue.main.async { self.input = input }
    }

    func spiceInputUnavailable(_ connection: CSConnection, input: CSInput) {
        DispatchQueue.main.async {
            guard input == self.input else { return }
            self.input = nil
        }
    }

    func spiceAgentConnected(
        _ connection: CSConnection, supportingFeatures features: CSConnectionAgentFeature
    ) {}

    func spiceAgentDisconnected(_ connection: CSConnection) {}

    func spiceForwardedPortOpened(_ connection: CSConnection, port: CSPort) {}

    func spiceForwardedPortClosed(_ connection: CSConnection, port: CSPort) {}
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(
        Data("usage: utm-view <spice socket of a VM that utm-qemu runs>\n".utf8))
    exit(1)
}
guard let device = MTLCreateSystemDefaultDevice() else {
    FileHandle.standardError.write(Data("utm-view: this Mac has no Metal device\n".utf8))
    exit(1)
}
guard CSMain.shared.spiceStart() else {
    FileHandle.standardError.write(Data("utm-view: the spice worker did not start\n".utf8))
    exit(1)
}

let viewer = Viewer(socket: URL(fileURLWithPath: CommandLine.arguments[1]), device: device)
let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.delegate = viewer
app.run()
