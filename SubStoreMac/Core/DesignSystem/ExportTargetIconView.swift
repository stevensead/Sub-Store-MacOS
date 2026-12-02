import AppKit
import SwiftUI

/// 导出弹窗统一 32×32pt 官方客户端图标容器：
/// - `SubStorePalette.subtle` 浅底 + 8pt 连续圆角 + 4pt 内边距；
/// - 12 个 PNG 客户端图标保留原彩（`.original`），`URI` / `JSON` 矢量图标按模板色适配深浅模式；
/// - 资源异常缺失时自动回退至对应 SF Symbol。
struct ExportTargetIconView: View {
  let target: ExportTarget
  var size: CGFloat = 32
  var padding: CGFloat = 4

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallTile, style: .continuous)
    Group {
      if NSImage(named: NSImage.Name(target.assetName)) != nil {
        if target.usesTemplateIcon {
          Image(target.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(SubStorePalette.ink)
        } else {
          Image(target.assetName)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
        }
      } else {
        Image(systemName: target.systemImage)
          .font(SubStoreTypography.icon(15, .medium))
          .foregroundStyle(target == .universal ? SubStorePalette.primaryInk : SubStorePalette.ink2)
      }
    }
    .padding(padding)
    .frame(width: size, height: size)
    .background(SubStorePalette.subtle, in: shape)
    .overlay(
      shape.strokeBorder(SubStorePalette.lineSubtle, lineWidth: SubStoreMetrics.Size.hairline)
    )
    .accessibilityHidden(true)
  }
}
