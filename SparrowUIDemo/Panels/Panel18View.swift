import Foundation
import Observation
import SparrowUI

struct Panel18View: PanelView {
  var body: some View {
    Group {
      Rectangle()
        .fill(Color.primaryBackground)
        .onPointerDown {
          // Even though there is an animation applied here, the Text element should
          // just snap into place. It's position should not animate. Alignment should
          // be treated as fixed.
          withAnimation {
            if model == nil {
              model = .init()
            } else {
              model = nil
            }
          }
        }

      Group { geom in
        IfLet(model) { model in
          itemView(for: model)
        }
      }
      .height(40)
      .padding(.horizontal, 40)
      .alignment(.center)
    }
  }

  @Observable
  final class ItemModel: Identifiable {
    let id = UUID()
  }

  @State private var model: ItemModel?

  private func itemView(for model: ItemModel) -> some View {
    Text("This text should pop-in without animation!")
      .alignment(.center)
  }
}