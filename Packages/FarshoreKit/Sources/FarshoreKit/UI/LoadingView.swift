import SwiftUI

/// The dark before the first light: a line where the sea will be, and something
/// coming up behind it.
///
/// The line is drawn exactly where the title's own horizon lies, so what the
/// loading screen dissolves into is the same picture with the rest of it
/// filled in.
struct LoadingView: View {
    var hasFailed = false
    @State private var light = 0.0
    @State private var line = 0.0
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        GeometryReader { space in
            let horizon = space.size.height * Staging.title.horizon
            ZStack {
                Theme.ink
                Ellipse()
                    .fill(RadialGradient(colors: [Theme.ember.opacity(0.55), Color(red: 0.55, green: 0.22, blue: 0.20).opacity(0.28), .clear],
                                         center: .center, startRadius: 0, endRadius: space.size.width * 0.32))
                    .frame(width: space.size.width * 0.9, height: space.size.height * 0.7)
                    .position(x: space.size.width * 0.5, y: horizon)
                    .mask(alignment: .top) { Rectangle().frame(height: horizon) }
                    .opacity(light)
                Rectangle()
                    .fill(LinearGradient(colors: [.clear, Theme.bone.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(width: space.size.width * line, height: 1)
                    .position(x: space.size.width * 0.5, y: horizon)
                Text(hasFailed ? "farshore.load.failed" : "farshore.loading", bundle: .module)
                    .font(Theme.display(16, .medium, relativeTo: .body))
                    .tracking(3)
                    .foregroundStyle(Theme.bone.opacity(hasFailed ? 0.9 : 0.55))
                    .position(x: space.size.width * 0.5, y: horizon + 42)
                    .opacity(hasFailed ? 1 : line)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: isStill ? 0.3 : 1.1)) { line = 0.62 }
            withAnimation(isStill ? .easeOut(duration: 0.3) : .easeInOut(duration: 3.2)) { light = 1 }
        }
        .accessibilityElement(children: .combine)
    }
}
