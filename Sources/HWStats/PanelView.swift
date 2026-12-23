import SwiftUI

struct PanelView: View {
    static let size = CGSize(width: 600, height: 270)

    let model: PanelModel
    let store: StatsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let grown = model.isExpanded || reduceMotion
        let shapeSize = grown ? Self.size : model.notchSize
        let shape = NotchShape(topRadius: grown ? 8 : 0, bottomRadius: grown ? 24 : 10)

        ZStack(alignment: .top) {
            shape
                .fill(.black)
                .frame(width: shapeSize.width, height: shapeSize.height)
                // Without a notch there is nothing to blend into, so draw nothing while closed.
                .opacity(model.isExpanded || (model.hasNotch && !reduceMotion) ? 1 : 0)
            if model.isExpanded {
                DashboardView(store: store, notchSize: model.hasNotch ? model.notchSize : .zero)
                    .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
                    .mask(alignment: .top) { shape.frame(width: shapeSize.width, height: shapeSize.height) }
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeIn(duration: 0.2).delay(reduceMotion ? 0 : 0.1)),
                        removal: .opacity.animation(.easeOut(duration: 0.1))
                    ))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.18), value: model.isExpanded)
        .environment(\.colorScheme, .dark)
        .fontDesign(.rounded)
        .monospacedDigit()
    }
}
