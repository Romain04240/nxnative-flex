import Foundation

struct AdvancedSetting: Identifiable {
    let id: String
    let label: String
    let choices: [(value: String, title: String)]
    let range: ClosedRange<Double>?
    let step: Double?
    let target: Platform?

    init(_ id: String, _ label: String, _ choices: [(String, String)] = [("1", "On"), ("0", "Off")],
         target: Platform? = nil) {
        self.id = id
        self.label = label
        self.choices = choices
        self.range = nil
        self.step = nil
        self.target = target
    }

    init(_ id: String, _ label: String, range: ClosedRange<Double>, step: Double, target: Platform? = nil) {
        self.id = id
        self.label = label
        self.choices = []
        self.range = range
        self.step = step
        self.target = target
    }

    func permits(_ value: String) -> Bool {
        if let range, let number = Double(value) { return number.isFinite && range.contains(number) }
        return choices.contains { $0.value == value }
    }

    static let settings: [AdvancedSetting] = [
        .init("DM_FPS_TARGET", "Target frame rate", ["30","40","60","120"].map { ($0, "\($0) FPS") }),
        .init("DM_DYNAMIC_RESOLUTION", "Dynamic resolution"),
        .init("DM_OPMODE", "Console mode", [("1", "Docked"), ("0", "Handheld")]),
        .init("DM_PRESENT_UPSCALE", "Display upscaling", [("off", "Standard"), ("metalfx", "MetalFX")]),
        .init("DM_UPSCALER", "Game upscaling", [("game", "Game default"), ("metalfx", "MetalFX")]),
        .init("DM_HDR", "HDR", [("0", "Off"), ("1", "BT.2446"), ("2", "Game HDR")]),
        .init("DM_NVN_ANISO", "Texture filtering", [("0", "Game default")] + ["2","4","8","16"].map { ($0, "\($0)×") }, target: .mac),
        .init("DM_FULLSCREEN", "Display mode", [("0", "Windowed"), ("1", "Fullscreen")], target: .mac),
        .init("DM_PICTURE_FIT", "Picture mode", [("fit", "Fit"), ("fill", "Fill")]),
        .init("DM_ROTATION", "Rotation", [("auto", "Automatic"), ("landscape", "Landscape"), ("portrait", "Portrait")], target: .mobile),
        .init("DM_TOUCH_HAPTICS", "Touch feedback", target: .mobile),
        .init("DM_RUMBLE", "Controller vibration"),
        .init("DM_RUMBLE_GAIN", "Vibration strength", range: 0...3, step: 0.1),
        .init("DM_RUMBLE_MIN", "Minimum vibration", range: 0...0.9, step: 0.05),
        .init("DM_PAD_PRESS_TO_JOIN", "Press a button to join"),
        .init("DM_SW2", "Switch 2 controllers"),
        .init("DM_MIC", "Microphone", target: .mac),
        .init("DM_MIC_GAIN", "Microphone gain", range: 1...8, step: 0.5, target: .mac),
        .init("DM_SCREEN_ASPECT", "Screen proportions", [("auto", "Match screen"), ("1.6", "16:10"), ("1.43", "1.43:1"), ("0", "16:9")]),
        .init("DM_PRESENT_SNAP", "Frame buffering"),
        .init("DM_PSO_MTL4", "Metal 4 pipelines"),
        .init("DM_PSO_PREBUILD", "Prebuild pipelines"),
        .init("DM_NVN_ENC_THREAD", "Graphics encoding thread"),
        .init("DM_FPS_HOLD", "Hold late frames", [("on", "On"), ("off", "Off")]),
        .init("DM_METAL_HUD", "Metal performance overlay")
    ]
}
