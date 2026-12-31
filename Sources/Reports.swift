// "Report a bug" and "Request a feature". Nobody wants to type much with a remote, so a phone
// does it: the picture opens GitHub's page there, with the version filled in.

import RustTubeCore
import SwiftUI

struct ReportPage: View {
    enum Kind: String, Identifiable {
        case bug, idea
        var id: Self { self }
    }

    private struct Report: Encodable {
        var kind: String
        var tv = true
        var device: String
    }

    private struct Answer: Decodable { var address: String }

    let kind: Kind
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            palette[.surface].ignoresSafeArea()
            VStack(spacing: 50) {
                HStack(spacing: 90) {
                    if let picture = Self.address(kind).flatMap({ SignInPage.picture(of: $0) }) {
                        Image(uiImage: picture)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 440, height: 440)
                            .padding(28)
                            .background(.white, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 26) {
                        Text(said(kind == .bug ? "Report a bug" : "Request a feature")).font(.google(50, .bold)).foregroundStyle(palette[.onSurface])
                        Text("1. Scan the picture with your phone\n2. Write on GitHub's page, and send it there").font(.google(30)).foregroundStyle(palette[.onSurfaceVariant])
                        Text(verbatim: "github.com/TrapNewz/PinchyPlay-TV/issues").font(.google(30, .semibold)).foregroundStyle(palette[.primary])
                        Text("You need an account at GitHub, and everybody can read it. The version of this app and of tvOS are filled in, nothing else.")
                            .font(.google(25))
                            .foregroundStyle(palette[.onSurfaceVariant])
                    }
                    .frame(maxWidth: 820, alignment: .leading)
                }
                Button("Done") { dismiss() }.buttonStyle(Pill())
            }
        }
    }

    private static func address(_ kind: Kind) -> String? {
        var about = utsname()
        uname(&about)
        let model = withUnsafeBytes(of: about.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let device = "PinchyPlay TV \(version), \(model), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        guard let input = try? JSONEncoder().encode(Report(kind: kind.rawValue, device: device)), let page: Answer = Core.value(rt_issue, input) else { return nil }
        return page.address
    }
}
