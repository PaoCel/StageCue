import SwiftUI

enum Booth {
    static let background = Color(red: 0.078, green: 0.071, blue: 0.059)
    static let panel = Color(red: 0.110, green: 0.102, blue: 0.090)
    static let raised = Color(red: 0.145, green: 0.133, blue: 0.114)
    static let line = Color(red: 0.275, green: 0.243, blue: 0.200)
    static let ink = Color(red: 0.953, green: 0.929, blue: 0.894)
    static let muted = Color(red: 0.604, green: 0.569, blue: 0.525)
    static let amber = Color(red: 0.910, green: 0.627, blue: 0.290)
    static let tally = Color(red: 0.769, green: 0.286, blue: 0.173)
    static let moss = Color(red: 0.490, green: 0.541, blue: 0.471)
}

extension Font {
    static let boothMark = Font.system(size: 13, weight: .semibold, design: .monospaced)
    static let boothCue = Font.system(.body, design: .monospaced).weight(.semibold)
    static let boothTitle = Font.system(size: 28, weight: .semibold)
    static let boothPrompt = Font.system(size: 22, weight: .regular)
    static let boothGO = Font.system(size: 20, weight: .semibold)
    static let boothSection = Font.system(size: 11, weight: .semibold)
}

struct BoothButton: View {
    var title: String
    var prominent = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .frame(minHeight: 36)
                .padding(.horizontal, 12)
        }
        .buttonStyle(.borderedProminent)
        .tint(prominent ? Booth.amber : Booth.raised)
        .foregroundStyle(prominent ? Color.black : Booth.ink)
    }
}
