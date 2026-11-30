import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// Pull down a Tailwind price alert to see a mini boarding pass.
class NotificationViewController: UIViewController, UNNotificationContentExtension {

    /// Connected in MainInterface.storyboard; hidden in favor of the SwiftUI pass.
    @IBOutlet var label: UILabel?

    private var host: UIHostingController<MiniPass>?

    override func viewDidLoad() {
        super.viewDidLoad()
        label?.isHidden = true
        view.backgroundColor = .clear
    }

    func didReceive(_ notification: UNNotification) {
        let pass = MiniPass(info: MiniPass.Info(notification.request.content.userInfo))
        if let host {
            host.rootView = pass
            return
        }
        let controller = UIHostingController(rootView: pass)
        controller.view.backgroundColor = .clear
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(controller)
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        controller.didMove(toParent: self)
        host = controller
        preferredContentSize = CGSize(width: view.bounds.width, height: 168)
    }
}

/// The trip as a small paper pass with an airline-color band.
struct MiniPass: View {
    struct Info {
        var kind = ""
        var origin = ""
        var destination = ""
        var dates = ""
        var airline = ""
        var color = Color(red: 1, green: 0x6B / 255, blue: 0x2C / 255)
        var oldPrice: String?
        var newPrice: String?

        init(_ info: [AnyHashable: Any]) {
            kind = info["kind"] as? String ?? ""
            origin = info["origin"] as? String ?? ""
            destination = info["destination"] as? String ?? ""
            dates = info["dates"] as? String ?? ""
            airline = info["airline"] as? String ?? ""
            if let hex = info["color"] as? String, let v = UInt32(hex, radix: 16) {
                color = Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
            }
            let currency = info["currency"] as? String ?? "USD"
            func money(_ key: String) -> String? {
                guard let value = info[key] as? Double else { return nil }
                return value.formatted(.currency(code: currency).precision(.fractionLength(0)))
            }
            oldPrice = money("oldPrice")
            newPrice = money("newPrice")
        }
    }

    let info: Info

    private let paper = Color(red: 0xF2 / 255, green: 0xEF / 255, blue: 0xE8 / 255)
    private let ink = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x1A / 255)
    private let muted = Color(red: 0x77 / 255, green: 0x73 / 255, blue: 0x6A / 255)

    private var changeColor: Color {
        switch info.kind {
        case "drop", "target", "nearby": Color(red: 0x1F / 255, green: 0x7A / 255, blue: 0x4D / 255)
        case "jump": Color(red: 0xB4 / 255, green: 0x23 / 255, blue: 0x18 / 255)
        default: ink
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                code(info.origin)
                Spacer()
                Image(systemName: "airplane")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                code(info.destination)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background {
                ZStack {
                    info.color
                    // A simple livery wedge.
                    GeometryReader { geo in
                        Path { p in
                            let w = geo.size.width, h = geo.size.height
                            p.move(to: CGPoint(x: w * 0.55, y: h))
                            p.addLine(to: CGPoint(x: w * 0.8, y: 0))
                            p.addLine(to: CGPoint(x: w, y: 0))
                            p.addLine(to: CGPoint(x: w, y: h))
                            p.closeSubpath()
                        }
                        .fill(.black.opacity(0.22))
                    }
                }
            }

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.airline.isEmpty ? info.dates : "\(info.airline) · \(info.dates)")
                        .font(.caption)
                        .foregroundStyle(muted)
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let new = info.newPrice {
                            Text(new)
                                .font(.system(size: 28, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(changeColor)
                        }
                        if let old = info.oldPrice, info.kind != "reminder" {
                            Text(old)
                                .font(.subheadline)
                                .monospacedDigit()
                                .strikethrough()
                                .foregroundStyle(muted)
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(paper)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(12)
    }

    private func code(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 30, weight: .semibold))
            .tracking(1)
            .foregroundStyle(.white)
    }
}
