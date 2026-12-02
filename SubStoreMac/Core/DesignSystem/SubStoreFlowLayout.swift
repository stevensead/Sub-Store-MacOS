import SwiftUI

/// 纯 SwiftUI 原生流式换行布局（iOS 16+ `Layout` 协议，用于 Chip 网格自动折行）。
struct SubStoreFlowLayout: Layout {
  var horizontalSpacing: CGFloat = 8
  var verticalSpacing: CGFloat = 8

  func sizeThatFits(
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) -> CGSize {
    let maxWidth = proposal.width ?? .infinity
    var currentX: CGFloat = 0
    var currentY: CGFloat = 0
    var rowHeight: CGFloat = 0
    var usedWidth: CGFloat = 0

    for subview in subviews {
      let size = subview.sizeThatFits(.unspecified)
      if currentX > 0, currentX + size.width > maxWidth {
        currentX = 0
        currentY += rowHeight + verticalSpacing
        rowHeight = 0
      }
      currentX += size.width
      usedWidth = max(usedWidth, currentX)
      currentX += horizontalSpacing
      rowHeight = max(rowHeight, size.height)
    }

    let totalHeight = subviews.isEmpty ? 0 : currentY + rowHeight
    return CGSize(
      width: proposal.width ?? usedWidth,
      height: totalHeight
    )
  }

  func placeSubviews(
    in bounds: CGRect,
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) {
    var currentX = bounds.minX
    var currentY = bounds.minY
    var rowHeight: CGFloat = 0

    for subview in subviews {
      let size = subview.sizeThatFits(.unspecified)
      if currentX > bounds.minX, currentX + size.width > bounds.maxX + 0.5 {
        currentX = bounds.minX
        currentY += rowHeight + verticalSpacing
        rowHeight = 0
      }
      subview.place(
        at: CGPoint(x: currentX, y: currentY),
        anchor: .topLeading,
        proposal: ProposedViewSize(size)
      )
      currentX += size.width + horizontalSpacing
      rowHeight = max(rowHeight, size.height)
    }
  }
}
