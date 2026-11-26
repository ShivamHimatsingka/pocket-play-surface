import SwiftUI

enum Theme {
    static let background = Color(red: 0.11, green: 0.11, blue: 0.17)
    static let control = Color(red: 0.23, green: 0.23, blue: 0.30)
    static let controlOn = Color(red: 0.42, green: 0.42, blue: 0.52)
    static let accent = Color(red: 0.25, green: 0.55, blue: 1.0)
    static let whiteKey = Color(white: 0.88)
    static let blackKey = Color(white: 0.17)
    static let pad = Color(white: 0.84)
    static let padAccidental = Color(white: 0.64)
    static let stripTrack = Color(red: 0.06, green: 0.06, blue: 0.09)
    static let text = Color(white: 0.9)
    static let dimText = Color(white: 0.55)
}

struct PillToggle: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        Button { isOn.toggle() } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(isOn ? Theme.controlOn : Theme.control, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}
