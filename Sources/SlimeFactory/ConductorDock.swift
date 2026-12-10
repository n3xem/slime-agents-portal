import AppKit
import SwiftUI

struct Notch: Equatable {
    var center: CGPoint
    var radius: CGFloat
}

struct NotchedPanelShape: Shape {
    let notch: Notch?
    var cornerRadius: CGFloat = 18

    func path(in rect: CGRect) -> Path {
        let plate = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
        guard let notch else { return plate }
        let r = notch.radius
        let hole = CGPath(ellipseIn: CGRect(x: notch.center.x - r, y: notch.center.y - r, width: r * 2, height: r * 2), transform: nil)
        return Path(plate.cgPath.subtracting(hole))
    }
}

struct ConductorDock: View {
    @ObservedObject var session: ClaudeSession
    let notch: Notch
    let fold: () -> Void

    private let color = Color(red: 0.52, green: 0.32, blue: 0.9)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let headerLeft = notch.center.x + notch.radius + 8
            let terminalTop = notch.center.y + notch.radius + 4
            ZStack(alignment: .topLeading) {
                NotchedPanelShape(notch: notch)
                    .fill(Color(red: 0.055, green: 0.06, blue: 0.085))
                    .shadow(color: color.opacity(0.35), radius: 40)
                    .shadow(color: .black.opacity(0.6), radius: 20, y: 10)
                NotchedPanelShape(notch: notch)
                    .stroke(LinearGradient(colors: [color.opacity(0.95), color.opacity(0.2)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1.5)

                HStack(spacing: 8) {
                    Text((session.currentDirectory as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    CloseButton(action: fold, help: "管理スライムに畳む", symbol: "arrow.down.right.and.arrow.up.left")
                }
                .frame(width: max(0, w - 14 - headerLeft))
                .offset(x: headerLeft, y: 14)

                terminal
                    .frame(width: max(0, w - 20), height: max(0, h - terminalTop - 10))
                    .offset(x: 10, y: terminalTop)
            }
        }
    }

    private var terminal: some View {
        ZStack {
            TerminalHost(terminal: session.nsView)
            if session.exited {
                VStack(spacing: 12) {
                    Text("セッションは終了しました" + (session.exitCode.map { "（終了コード \($0)）" } ?? ""))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Button("会話を再開する") { session.start(resume: true) }
                        .buttonStyle(.borderedProminent)
                        .tint(color)
                }
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.75)))
            }
        }
        .background(Color(red: 0.055, green: 0.06, blue: 0.085))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

var dockCursor: NSCursor?

struct DockResizeHandle: View {
    let axis: Axis
    let active: Bool
    @State private var hover = false

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
            Capsule()
                .fill(Color.white.opacity(active ? 0.55 : hover ? 0.35 : 0))
                .frame(width: axis == .vertical ? 4 : 44, height: axis == .vertical ? 44 : 4)
        }
        .onHover { inside in
            hover = inside
            if inside || active { dockCursor = axis == .vertical ? .resizeLeftRight : .resizeUpDown } else { dockCursor = nil }
        }
        .onChange(of: active) { _, now in
            if !now && !hover { dockCursor = nil }
        }
        .animation(.easeOut(duration: 0.15), value: hover)
        .help(axis == .vertical ? "ドラッグで幅を変える" : "ドラッグで高さを変える")
    }
}
