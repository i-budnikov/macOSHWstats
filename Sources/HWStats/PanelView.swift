import SwiftUI

struct PanelView: View {
    static let size = CGSize(width: 720, height: 300)

    let model: PanelModel
    let store: StatsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let banner = model.isExpanded ? nil : model.alert
        // Without a notch the banner only needs a margin above its content.
        let bannerInset = model.hasNotch ? model.notchSize.height : 6
        let bannerSize = CGSize(width: 340, height: bannerInset + 46)
        let grown = model.isExpanded || banner != nil
        let shapeSize = model.isExpanded ? Self.size : banner != nil ? bannerSize : model.notchSize
        let shape = NotchShape(topRadius: grown ? 8 : 0, bottomRadius: model.isExpanded ? 24 : grown ? 18 : 10)

        ZStack(alignment: .top) {
            if reduceMotion {
                // Fixed sizes, so that only the opacity changes.
                NotchShape(topRadius: 8, bottomRadius: 24)
                    .fill(.black)
                    .opacity(model.isExpanded ? 1 : 0)
                NotchShape(topRadius: 8, bottomRadius: 18)
                    .fill(.black)
                    .frame(width: bannerSize.width, height: bannerSize.height)
                    .opacity(banner != nil ? 1 : 0)
            } else {
                shape
                    .fill(.black)
                    .frame(width: shapeSize.width, height: shapeSize.height)
                    // Without a notch there is nothing to blend into, so draw nothing while closed.
                    .opacity(grown || model.hasNotch ? 1 : 0)
            }
            if model.isExpanded {
                DashboardView(store: store, notchSize: model.hasNotch ? model.notchSize : .zero)
                    .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
                    .mask(alignment: .top) {
                        if reduceMotion {
                            Rectangle()
                        } else {
                            shape.frame(width: shapeSize.width, height: shapeSize.height)
                        }
                    }
                    .transition(contentTransition)
            }
            if let banner {
                AlertBanner(alert: banner)
                    .padding(.top, bannerInset)
                    .frame(width: bannerSize.width, height: bannerSize.height)
                    .transition(contentTransition)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .animation(animation(isBanner: banner != nil), value: [model.isExpanded ? "panel" : "", banner?.title ?? ""])
        .environment(\.colorScheme, .dark)
        .fontDesign(.rounded)
        .monospacedDigit()
    }

    private var contentTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeIn(duration: 0.2).delay(reduceMotion ? 0 : 0.1)),
            removal: .opacity.animation(.easeOut(duration: 0.1))
        )
    }

    private func animation(isBanner: Bool) -> Animation {
        if reduceMotion { return .easeInOut(duration: 0.2) }
        return isBanner ? .spring(duration: 0.5, bounce: 0.45) : .spring(duration: 0.35, bounce: 0)
    }
}
