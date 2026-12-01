import Foundation
import Observation
import SparrowUI

struct Panel17View: PanelView {
  var body: some View {
    Group {
      Rectangle()
        .fill(Color.primaryBackground)
        .onPointerDown {
          withAnimation {
            models.append(.init())
          }
        }

      Group { geom in
        Repeated(0..<models.count, id: \.self) { index in
          Group {
            itemView
              .width(intendedItemWidth(for: geom))
              .alignment(.leading)
          }
          .clipped()
          .offset(x: itemOffset(for: geom, at: index))
          .width(itemWidth(for: geom, at: index))
          .onAppear {
            models[index].isExpanded = true
          }
        }
      }
      .height(40)
      .padding(.horizontal, 40)
      .alignment(.center)
    }
    .onAppear {
      models.append(.init())
    }
  }

  @Observable
  final class ItemModel {
    var isExpanded = false
  }

  @State private var models = [ItemModel]()

  private var itemView: some View {
    Rectangle()
      .fill(.blue.opacity(0.2))
      .stroke(.blue)
  }

  private func intendedItemWidth(for geom: GeometryProxy) -> CGFloat {
    let count = models.count
    guard count > 0 else { return 0 }
    return geom.size.width / CGFloat(count)
  }

  private func itemOffset(for geom: GeometryProxy, at index: Int) -> CGFloat {
    guard models[index].isExpanded else { return geom.size.width }
    let numExpanded = numExpanded
    guard numExpanded > 0 else { return 0 }
    let itemWidth = geom.size.width / CGFloat(numExpanded)
    return CGFloat(index) * itemWidth
  }

  private func itemWidth(for geom: GeometryProxy, at index: Int) -> CGFloat {
    guard models[index].isExpanded else { return 0 }
    let numExpanded = numExpanded
    guard numExpanded > 0 else { return 0 }
    return geom.size.width / CGFloat(numExpanded)
  }

  private var numExpanded: Int {
    var numExpanded = 0
    for model in models {
      if model.isExpanded {
        numExpanded += 1
      }
    }
    return numExpanded
  }
}