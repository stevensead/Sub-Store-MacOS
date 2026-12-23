import SwiftUI

/// 资源图标填充模式选择器（支持跟随全局或单资源覆写，并内置说明弹窗）。
struct ImageFitPicker: View {
  @Binding var selection: ImageFitMode?
  @State private var showsHelp = false

  private var options: [ImageFitMode?] {
    [nil] + ImageFitMode.allCases.map(Optional.some)
  }

  var body: some View {
    SubStoreMenuSelectRow(
      selection: $selection,
      options: options,
      optionLabel: { mode in
        mode?.title ?? L10n.tr("跟随全局设置")
      }
    ) {
      HStack(spacing: DesignToken.Spacing.extraSmall) {
        Text(L10n.tr("图标填充模式"))
          .foregroundStyle(SubStorePalette.ink)
        Button {
          showsHelp = true
        } label: {
          Image(systemName: "info.circle")
            .font(SubStoreTypography.icon(13, .medium))
            .foregroundStyle(SubStorePalette.ink3)
        }
        .buttonStyle(.plain)
        .help(L10n.tr("查看图标填充模式说明"))
        .accessibilityLabel(L10n.tr("图标填充模式说明"))
      }
    }
    .accessibilityIdentifier("图标填充模式选择")
    .alert(L10n.tr("图标填充模式"), isPresented: $showsHelp) {
      Button(L10n.tr("关闭")) {}
    } message: {
      Text(
        L10n.tr(
          """
          完整显示：保持比例并完整显示长边。
          裁剪填充：保持比例填满区域并裁剪长边。
          拉伸填充：拉伸至整个区域。
          原始尺寸：保持图片原有尺寸。
          自动缩小：在原始尺寸与完整显示中选择较小结果。
          """
        )
      )
    }
  }
}
