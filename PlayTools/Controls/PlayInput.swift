import Foundation
import UIKit
import GameController

// swiftlint:disable file_length

// This class is a coordinator (and module entrance), coordinating other concrete classes

@objc class PlayInput: NSObject {
    @objc static let shared = PlayInput()

    static var touchQueue = DispatchQueue.init(label: "playcover.toucher",
                                               qos: .userInteractive,
                                               autoreleaseFrequency: .workItem)

    var shouldProcessMouseClick: Bool {
        !disbleMouseClickWhenNotFocused && !disableMouseClickInCertainViews
    }

    private var disbleMouseClickWhenNotFocused = false

    @objc var disableMouseClickInCertainViews = false

    @objc func drainMainDispatchQueue() {
        _dispatch_main_queue_callback_4CF(nil)
    }

    func initialize() {
        // drain the dispatch queue every frame for responding to GCController events
        let displaylink = CADisplayLink(target: self, selector: #selector(drainMainDispatchQueue))
        displaylink.add(to: .main, forMode: .common)

        initializeFeatures()

        if !PlaySettings.shared.keymapping {
            return
        }

        let centre = NotificationCenter.default
        let main = OperationQueue.main

        centre.addObserver(forName: NSNotification.Name(rawValue: "NSWindowDidBecomeKeyNotification"), object: nil,
            queue: main) { _ in
            if PlaySettings.shared.ignoreClicksWhenNotFocused {
                self.disbleMouseClickWhenNotFocused = false
            }
            if mode.cursorHidden() {
                AKInterface.shared!.warpCursor()
            }
        }

        centre.addObserver(forName: NSNotification.Name(rawValue: "NSWindowDidResignKeyNotification"), object: nil,
            queue: main) { _ in
            if PlaySettings.shared.ignoreClicksWhenNotFocused {
                self.disbleMouseClickWhenNotFocused = true
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 5, qos: .utility) {
            if mode.cursorHidden() || !ActionDispatcher.cursorHideNecessary {
                return
            }
            Toast.initialize()
        }

        if PlaySettings.shared.delayKeymapInitialization {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, qos: .utility) {
                mode.initialize()
            }
        } else {
            mode.initialize()
        }
    }

    private func initializeFeatures() {
        if PlaySettings.shared.disableBuiltinMouse {
            simulateGCMouseDisconnect()
        }

        if PlaySettings.shared.disableBuiltinKeyboard {
            simulateGCKeyboardDisconnect()
        }

        if PlaySettings.shared.enhanceBuiltinMouse {
            EnhancedBuiltinMouseSupport.shared.initialize()
        }

        if PlaySettings.shared.supportMultipleMice {
            MultipleMiceSupport.shared.initialize()
        }

        if !PlaySettings.shared.keymapping && PlaySettings.shared.preventKeyboardBeepSound {
            disableBeepSoundWhenKeymappingDisabled()
        }

        if PlaySettings.shared.minecraftFixKeyboardMouse {
            applyMinecraftKeyboardMouseFix()
        }
    }

    private func simulateGCKeyboardDisconnect() {
        NotificationCenter.default.addObserver(
            forName: .GCKeyboardDidConnect,
            object: nil,
            queue: .main
        ) { nofitication in
            guard let keyboard = nofitication.object as? GCKeyboard else {
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1)) {
                keyboard.keyboardInput?.keyChangedHandler = nil
            }
        }
    }

    private func simulateGCMouseDisconnect() {
        NotificationCenter.default.addObserver(
            forName: .GCMouseDidConnect,
            object: nil,
            queue: .main
        ) { nofitication in
            guard let mouse = nofitication.object as? GCMouse else {
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1)) {
                NotificationCenter.default.post(name: .GCMouseDidDisconnect, object: mouse)
                mouse.mouseInput?.leftButton.pressedChangedHandler = nil
                mouse.mouseInput?.leftButton.valueChangedHandler = nil
                mouse.mouseInput?.rightButton?.pressedChangedHandler = nil
                mouse.mouseInput?.rightButton?.valueChangedHandler = nil
                mouse.mouseInput?.middleButton?.pressedChangedHandler = nil
                mouse.mouseInput?.middleButton?.valueChangedHandler = nil
                mouse.mouseInput?.auxiliaryButtons?.forEach { button in
                    button.pressedChangedHandler = nil
                    button.valueChangedHandler = nil
                }
                mouse.mouseInput?.scroll.valueChangedHandler = nil
                mouse.mouseInput?.mouseMovedHandler = nil
            }
        }
    }

    private var isTextInputMode = false

    private func disableBeepSoundWhenKeymappingDisabled() {
        let centre = NotificationCenter.default
        let main = OperationQueue.main
        centre.addObserver(forName: UITextField.textDidEndEditingNotification, object: nil, queue: main) { _ in
            self.isTextInputMode = false
        }
        centre.addObserver(forName: UITextField.textDidBeginEditingNotification, object: nil, queue: main) { _ in
            self.isTextInputMode = true
        }
        centre.addObserver(forName: UITextView.textDidEndEditingNotification, object: nil, queue: main) { _ in
            self.isTextInputMode = false
        }
        centre.addObserver(forName: UITextView.textDidBeginEditingNotification, object: nil, queue: main) { _ in
            self.isTextInputMode = true
        }
        AKInterface.shared!.setupKeyboard(
            keyboard: { _, _, _, _ in
                if self.isTextInputMode {
                    return false
                }
                return true // Consume key events
            },
            swapMode: {
                if self.isTextInputMode {
                    return false
                }
                return true // Consume key events
            }
        )
    }

    private weak var mc_window: UIWindow?

    private var mc_isPointerLocked: Bool {
        if mc_window == nil {
            mc_window = screen.keyWindow
        }
        return mc_window?.isPointerLocked ?? false
    }

    private func applyMinecraftKeyboardMouseFix() {
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(1)) {
            // Re-post the notifications as a workaround for the game not detecting the devices.
            if let mouse = GCMouse.current {
                NotificationCenter.default.post(name: .GCMouseDidConnect, object: mouse)
            }
            if let keyboard = GCKeyboard.coalesced {
                NotificationCenter.default.post(name: .GCKeyboardDidConnect, object: keyboard)
            }

            // Make sure this block is executed after class MultipleMiceSupport
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(5)) {
                self.applyMinecraftScrollWheelPatch()
            }
        }
    }

    private func applyMinecraftScrollWheelPatch() {
        for mouse in GCMouse.mice() {
            guard let scrollHandler = mouse.mouseInput?.scroll.valueChangedHandler else {
                continue
            }

            if mouse.isTrackpad {
                mouse.mouseInput?.scroll.valueChangedHandler = { dpad, xValue, yValue in
                    if self.mc_isPointerLocked {
                        scrollHandler(dpad, xValue, yValue)
                    } else {
                        // Only swap the scroll axes when the cursor is visible
                        scrollHandler(dpad, yValue, xValue)
                    }
                }
            } else {
                let enhanceScrollWheel = PlaySettings.shared.minecraftEnhanceScrollWheel
                let scrollDetector = GCMouseScrollActionDetector()
                scrollDetector.onScrollUp = { [weak mouse] in
                    if let dpad = mouse?.mouseInput?.scroll {
                        scrollHandler(dpad, 1.0, 0.0)
                    }
                }
                scrollDetector.onScrollDown = { [weak mouse] in
                    if let dpad = mouse?.mouseInput?.scroll {
                        scrollHandler(dpad, -1.0, 0.0)
                    }
                }

                mouse.mouseInput?.scroll.valueChangedHandler = { dpad, xValue, yValue in
                    if self.mc_isPointerLocked && enhanceScrollWheel {
                        // Detect ScrollUp / ScrollDown actions manually
                        scrollDetector.update(delta: yValue)
                    } else {
                        // Always swap the scroll axes
                        scrollHandler(dpad, yValue, xValue)
                    }
                }
            }
        }
    }

    private var isShowCursor = true

    @objc func showCursor() {
        if !isShowCursor {
            isShowCursor = true
            AKInterface.shared?.unhideCursor()
        }
    }

    @objc func hideCursorWithoutWarp() {
        if isShowCursor {
            isShowCursor = false
            AKInterface.shared?.hideCursorWithoutWarp()
        }
    }
}

class EnhancedBuiltinMouseSupport {
    static let shared = EnhancedBuiltinMouseSupport()
    private var timer: DispatchSourceTimer?

    func initialize() {
        // Always use the Option key to hide the cursor
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: 0.1)
        timer.setEventHandler {
            ActionDispatcher.cursorHideNecessary = true
        }
        timer.resume()
        self.timer = timer

        // Forward mouse events to the app only when the cursor is hidden
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(5)) {
            if let mouse = GCMouse.current {
                self.wrapMouseEventHandlers(mouse)
            }

            NotificationCenter.default.addObserver(
                forName: .GCMouseDidConnect,
                object: nil,
                queue: .main
            ) { nofitication in
                if let mouse = nofitication.object as? GCMouse {
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1)) {
                        self.wrapMouseEventHandlers(mouse)
                    }
                }
            }
        }
    }

    private func wrapMouseEventHandlers(_ currentMouse: GCMouse) {
        let leftButtonHandler = currentMouse.mouseInput?.leftButton.pressedChangedHandler
        let rightButtonHandler = currentMouse.mouseInput?.rightButton?.pressedChangedHandler
        let middleButtonHandler = currentMouse.mouseInput?.middleButton?.pressedChangedHandler
        let mouseMovedHandler = currentMouse.mouseInput?.mouseMovedHandler
        let scrollWheelHandler = currentMouse.mouseInput?.scroll.valueChangedHandler
        let sensitivity = PlaySettings.shared.sensitivity * 2

        for mouse in GCMouse.mice() {
            mouse.mouseInput?.leftButton.pressedChangedHandler = { button, value, pressed in
                if ControlMode.mode.cursorHidden() {
                    leftButtonHandler?(button, value, pressed)
                }
            }

            mouse.mouseInput?.rightButton?.pressedChangedHandler = { button, value, pressed in
                if ControlMode.mode.cursorHidden() {
                    rightButtonHandler?(button, value, pressed)
                }
            }

            mouse.mouseInput?.middleButton?.pressedChangedHandler = { button, value, pressed in
                if ControlMode.mode.cursorHidden() {
                    middleButtonHandler?(button, value, pressed)
                }
            }

            mouse.mouseInput?.mouseMovedHandler = { mouse, deltaX, deltaY in
                if ControlMode.mode.cursorHidden() {
                    mouseMovedHandler?(mouse, deltaX * sensitivity, deltaY * sensitivity)
                }
            }

            mouse.mouseInput?.scroll.valueChangedHandler = scrollWheelHandler
        }
    }
}

class MultipleMiceSupport {
    static let shared = MultipleMiceSupport()

    func initialize() {
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(5)) {
            if let mouse = GCMouse.current {
                self.wrapMouseEventHandlers(mouse)
            }

            NotificationCenter.default.addObserver(
                forName: .GCMouseDidConnect,
                object: nil,
                queue: .main
            ) { nofitication in
                if let mouse = nofitication.object as? GCMouse {
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1)) {
                        self.wrapMouseEventHandlers(mouse)
                    }
                }
            }
        }
    }

    private func wrapMouseEventHandlers(_ currentMouse: GCMouse) {
        let leftPressedHandler = currentMouse.mouseInput?.leftButton.pressedChangedHandler
        let leftValueHandler = currentMouse.mouseInput?.leftButton.valueChangedHandler
        let rightPressedHandler = currentMouse.mouseInput?.rightButton?.pressedChangedHandler
        let rightValueHandler = currentMouse.mouseInput?.rightButton?.valueChangedHandler
        let middlePressedHandler = currentMouse.mouseInput?.middleButton?.pressedChangedHandler
        let middleValueHandler = currentMouse.mouseInput?.middleButton?.valueChangedHandler
        let mouseMovedHandler = currentMouse.mouseInput?.mouseMovedHandler
        let scrollWheelHandler = currentMouse.mouseInput?.scroll.valueChangedHandler

        for mouse in GCMouse.mice() {
            mouse.mouseInput?.leftButton.pressedChangedHandler = leftPressedHandler
            mouse.mouseInput?.leftButton.valueChangedHandler = leftValueHandler
            mouse.mouseInput?.rightButton?.pressedChangedHandler = rightPressedHandler
            mouse.mouseInput?.rightButton?.valueChangedHandler = rightValueHandler
            mouse.mouseInput?.middleButton?.pressedChangedHandler = middlePressedHandler
            mouse.mouseInput?.middleButton?.valueChangedHandler = middleValueHandler
            mouse.mouseInput?.mouseMovedHandler = mouseMovedHandler
            mouse.mouseInput?.scroll.valueChangedHandler = scrollWheelHandler
        }
    }
}

@objc class UnityEngineKeyboardSupport: NSObject {
    @objc static let shared = UnityEngineKeyboardSupport()
    private var unityView: UIView?
    @objc var isIntialized = false
    @objc var isActive = false

    @objc func initialize(_ unityView: UIView) {
        self.isIntialized = true

        if !PlaySettings.shared.keymapping {
            return
        }

        if unityView.responds(to: NSSelectorFromString("handleCommand:")) {
            self.unityView = unityView
            self.isActive = true
        }
    }

    func sendEvent(key: String, pressed: Bool) -> Bool {
        guard self.isActive else {
            return false
        }
        guard let unityView = self.unityView else {
            return false
        }
        guard let keyCommand = buildUIKeyCommand(key: key) else {
            return false
        }

        // The following code is tightly related to UnityView+Keyboard.mm.
        // It's an ugly workaround, but the only way to fix the keyboard lag issue.
        if pressed {
            // Force Unity to remeber the press time as (RealTime + 100000000),
            // so [UnityView processKeyboard] will not fire the KeyUp event
            pt_set_time_delta(100000000)
            unityView.perform(NSSelectorFromString("handleCommand:"), with: keyCommand)
            pt_set_time_delta(0)
        } else {
            // Force Unity to update the press time to (RealTime - 1),
            // then [UnityView processKeyboard] will fire the KeyUp event immediately (elapsed > 0.5s)
            pt_set_time_delta(-1)
            unityView.perform(NSSelectorFromString("handleCommand:"), with: keyCommand)
            pt_set_time_delta(0)
        }
        return true
    }

    private func buildUIKeyCommand(key: String) -> UIKeyCommand? {
        if key == "Btn" {
            return nil
        }

        if key == "Rshft" && PlaySettings.shared.nikkeTTSMiniGameRemapRightShift {
            return UIKeyCommand(input: "=",
                                modifierFlags: UIKeyModifierFlags(rawValue: 0),
                                action: #selector(doNothing))
        }

        if let modifierFlags = UnityEngineKeyboardSupport.keyToModifierFlags[key] {
            return UIKeyCommand(input: "", modifierFlags: modifierFlags, action: #selector(doNothing))
        }

        let input = UnityEngineKeyboardSupport.keyToCommandInput[key] ?? key.lowercased()
        return UIKeyCommand(input: input, modifierFlags: UIKeyModifierFlags(rawValue: 0), action: #selector(doNothing))
    }

    @objc private func doNothing() {}

    private static let keyToCommandInput: [String: String] = [
        "Spc": " ",
        "Tab": "\t",
        "Enter": "\r",
        "Del": UIKeyCommand.inputDelete,
        "Page Up": UIKeyCommand.inputPageUp,
        "Page Down": UIKeyCommand.inputPageDown,
        "Up": UIKeyCommand.inputUpArrow,
        "Down": UIKeyCommand.inputDownArrow,
        "Left": UIKeyCommand.inputLeftArrow,
        "Right": UIKeyCommand.inputRightArrow,
        "Esc": UIKeyCommand.inputEscape,
        "Home": UIKeyCommand.inputHome,
        "End": UIKeyCommand.inputEnd,
        "F1": UIKeyCommand.f1,
        "F2": UIKeyCommand.f2,
        "F3": UIKeyCommand.f3,
        "F4": UIKeyCommand.f4,
        "F5": UIKeyCommand.f5,
        "F6": UIKeyCommand.f6,
        "F7": UIKeyCommand.f7,
        "F8": UIKeyCommand.f8,
        "F9": UIKeyCommand.f9,
        "F10": UIKeyCommand.f10,
        "F11": UIKeyCommand.f11,
        "F12": UIKeyCommand.f12
    ]

    private static let keyToModifierFlags: [String: UIKeyModifierFlags] = [
        "Caps": .alphaShift,
        "Lshft": .shift,
        "Rshft": .shift,
        "LCtrl": .control,
        "RCtrl": .control,
        "LOpt": .alternate,
        "ROpt": .alternate,
        "LCmd": .command,
        "RCmd": .command
    ]
}

class GCMouseScrollActionDetector {
    public var onScrollUp: (() -> Void)?
    public var onScrollDown: (() -> Void)?
    private var resetTimer: Timer?
    private var lastDelta: Float = 0.0
    private var isScrolling = false
    private var didTrigger = false

    func update(delta: Float) {
        defer {
            lastDelta = delta
            isScrolling = true
            scheduleReset()
        }

        // Trigger an event if it is a fresh start
        if !isScrolling {
            didTrigger = true
            trigger(for: delta)
            return
        }

        // Reset the flag when direction changed
        if lastDelta.sign != delta.sign {
            didTrigger = false
            return
        }

        if !didTrigger {
            // Trigger a event when scroll delta is increasing
            if abs(lastDelta) < abs(delta) {
                didTrigger = true
                trigger(for: delta)
            }
        } else {
            // Reset the flag when scroll delta is decreased
            if abs(lastDelta) > abs(delta) {
                didTrigger = false
            }
        }
    }

    private func trigger(for delta: Float) {
        if delta > 0 {
            onScrollUp?()
        } else {
            onScrollDown?()
        }
    }

    private func scheduleReset() {
        // Cancel the existing timer
        resetTimer?.invalidate()

        // Start a new timer
        resetTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { _ in
            self.resetTimer = nil
            self.lastDelta = 0.0
            self.isScrolling = false
            self.didTrigger = false
        }
    }
}

extension UIResponder {
    private static weak var _currentFirstResponder: UIResponder?

    @objc private func _captureFirstResponder(_ sender: Any?) {
        UIResponder._currentFirstResponder = self
    }

    static func currentFirstResponder() -> UIResponder? {
        UIResponder._currentFirstResponder = nil

        UIApplication.shared.sendAction(
            #selector(_captureFirstResponder(_:)),
            to: nil,
            from: nil,
            for: nil
        )

        return UIResponder._currentFirstResponder
    }
}

extension UIView {
    func findKeyInput() -> UIKeyInput? {
        if let input = self as? UIKeyInput {
            return input
        }
        for subview in subviews {
            if let found = subview.findKeyInput() {
                return found
            }
        }
        return nil
    }
}

extension UIWindow {
    var isPointerLocked: Bool {
        return self.windowScene?.pointerLockState?.isLocked ?? false
    }
}

extension GCMouse {
    var isTrackpad: Bool {
        return self.vendorName?.lowercased().contains("trackpad") ?? false
    }
}
