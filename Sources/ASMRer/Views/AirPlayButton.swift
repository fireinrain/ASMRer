import AVKit
import SwiftUI

/// Native AirPlay route picker, so audio can be sent to HomePod, Apple TV
/// or any other AirPlay receiver. `AVPlayer` follows the picked route.
struct AirPlayButton: NSViewRepresentable {
    /// The now-playing screen is always dark, so the system glyph needs the
    /// dark appearance to stay visible there.
    var dark = false

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {
        nsView.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    }
}
