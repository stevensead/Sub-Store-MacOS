import SwiftUI

/// 常用快捷配置区（`Quick Setting Operator` / CommonBlock）：
/// - 采用桌面 2 列平铺网格直接展示全部 9 项快捷配置，零折叠隐藏；
/// - 点击任意选项或状态胶囊即实时写回 `draft.quickSetting`，再次点击当前高亮选项或清除按钮即恢复默认（不覆写节点原设置）。
struct CommonBlockView: View {
  @Binding var quickSetting: QuickSettingDraft
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let columns = [
    GridItem(.flexible(minimum: 280), spacing: 10, alignment: .top),
    GridItem(.flexible(minimum: 280), spacing: 10, alignment: .top),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      headerRow

      VStack(alignment: .leading, spacing: 12) {
        LazyVGrid(columns: columns, spacing: 10) {
          ForEach(QuickSettingOptionKey.allCases) { key in
            quickSettingTile(for: key)
          }
        }
      }
      .padding(14)
      .raised(
        .card,
        in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.resourceCard, style: .continuous)
      )

      Text(L10n.tr("点击任意选项直接写入 Quick Setting Operator（置于操作链首位执行）；再次点击高亮项或点击右侧清除按钮可恢复节点原设置。"))
        .font(SubStoreTypography.footnote)
        .foregroundStyle(SubStorePalette.ink3)
        .padding(.horizontal, 6)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("常用快捷配置桌面网格")
  }

  // MARK: - 区块顶栏

  private var headerRow: some View {
    HStack(spacing: 8) {
      Image(systemName: "slider.horizontal.below.square.filled.and.square")
        .font(SubStoreTypography.icon(13, .semibold))
        .foregroundStyle(SubStorePalette.control)

      Text(L10n.tr("常用快捷配置"))
        .font(SubStoreTypography.section)
        .foregroundStyle(SubStorePalette.ink2)

      StatusPill(
        L10n.tr(
          "已启用 %lld / %lld", quickSetting.configuredCount, QuickSettingOptionKey.allCases.count),
        tone: quickSetting.configuredCount > 0 ? .blue : .neutral
      )

      Spacer(minLength: 8)

      if quickSetting.configuredCount > 0 {
        Button {
          performAnimated {
            for key in QuickSettingOptionKey.allCases {
              quickSetting.remove(key)
            }
          }
        } label: {
          Label(L10n.tr("全部重置"), systemImage: "arrow.counterclockwise")
        }
        .buttonStyle(.quiet(.small))
        .accessibilityIdentifier("重置全部快捷配置")
      }
    }
    .padding(.horizontal, 6)
  }

  // MARK: - 单个 2 列平铺配置格

  private func quickSettingTile(for key: QuickSettingOptionKey) -> some View {
    let active = quickSetting.isConfigured(key)
    let currentValue = quickSetting.value(for: key)
    let shape = RoundedRectangle(
      cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)

    return HStack(spacing: 10) {
      Button {
        performAnimated {
          quickSetting.toggle(key)
        }
      } label: {
        HStack(spacing: 8) {
          Circle()
            .fill(active ? SubStorePalette.control : SubStorePalette.lineStrong)
            .frame(width: 7, height: 7)

          VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: key.title)
              .font(SubStoreTypography.body.weight(active ? .semibold : .medium))
              .foregroundStyle(SubStorePalette.ink)
              .lineLimit(1)
            Text(
              verbatim: active ? activeSubtitle(for: key, value: currentValue) : L10n.tr("保持节点原设置")
            )
            .font(SubStoreTypography.tag)
            .foregroundStyle(active ? SubStorePalette.control : SubStorePalette.ink3)
            .lineLimit(1)
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("快捷配置芯片-\(key.rawValue)")

      Spacer(minLength: 6)

      controlView(for: key, active: active, currentValue: currentValue)

      if active {
        Button {
          performAnimated {
            quickSetting.remove(key)
          }
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(SubStoreTypography.icon(14))
            .foregroundStyle(SubStorePalette.faint)
            .frame(width: 22, height: 22)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(L10n.tr("恢复「%@」为默认（不覆写）", key.title))
        .accessibilityLabel(L10n.tr("移除 %@", key.title))
        .accessibilityIdentifier("移除快捷配置-\(key.rawValue)")
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 9)
    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
    .background {
      shape.fill(active ? SubStorePalette.controlTint : SubStorePalette.subtle.opacity(0.65))
        .overlay {
          shape.strokeBorder(
            active ? SubStorePalette.control.opacity(0.45) : SubStorePalette.lineSubtle,
            lineWidth: active ? 1 : SubStoreMetrics.Size.hairline
          )
        }
    }
  }

  @ViewBuilder
  private func controlView(
    for key: QuickSettingOptionKey,
    active: Bool,
    currentValue: String
  ) -> some View {
    switch key.controlKind {
    case .segmented:
      HStack(spacing: 4) {
        ForEach(key.choices) { choice in
          let isSelected = active && currentValue == choice.value
          Button {
            performAnimated {
              if isSelected {
                quickSetting.remove(key)
              } else {
                quickSetting.setValue(choice.value, for: key)
              }
            }
          } label: {
            Text(verbatim: choice.title)
              .font(SubStoreTypography.pill.weight(isSelected ? .semibold : .medium))
              .foregroundStyle(isSelected ? SubStorePalette.primaryInk : SubStorePalette.ink2)
              .padding(.horizontal, 9)
              .padding(.vertical, 4)
              .background {
                RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.pill, style: .continuous)
                  .fill(isSelected ? SubStorePalette.primaryBg : SubStorePalette.card)
                  .overlay {
                    RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.pill, style: .continuous)
                      .strokeBorder(
                        isSelected ? SubStorePalette.control.opacity(0.5) : SubStorePalette.line,
                        lineWidth: SubStoreMetrics.Size.hairline
                      )
                  }
              }
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(isSelected ? .isSelected : [])
          .accessibilityIdentifier("快捷配置选项-\(key.rawValue)-\(choice.value)")
        }
      }
      .accessibilityIdentifier("快捷配置控件-\(key.rawValue)")

    case .picker:
      Menu {
        Button {
          performAnimated {
            quickSetting.remove(key)
          }
        } label: {
          if !active {
            Label(L10n.tr("保持默认（不覆写）"), systemImage: "checkmark")
          } else {
            Text(L10n.tr("保持默认（不覆写）"))
          }
        }
        Divider()
        ForEach(key.choices) { choice in
          Button {
            performAnimated {
              quickSetting.setValue(choice.value, for: key)
            }
          } label: {
            if active && currentValue == choice.value {
              Label(choice.title, systemImage: "checkmark")
            } else {
              Text(verbatim: choice.title)
            }
          }
        }
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "network")
            .font(SubStoreTypography.icon(11, .medium))
            .foregroundStyle(active ? SubStorePalette.control : SubStorePalette.ink3)
          Text(verbatim: active ? activeSubtitle(for: key, value: currentValue) : L10n.tr("默认"))
            .font(SubStoreTypography.pill.weight(active ? .semibold : .medium))
            .foregroundStyle(active ? SubStorePalette.primaryInk : SubStorePalette.ink2)
            .lineLimit(1)
          Image(systemName: "chevron.up.chevron.down")
            .font(SubStoreTypography.icon(9.5, .semibold))
            .foregroundStyle(SubStorePalette.faint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background {
          RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
            .fill(active ? SubStorePalette.primaryBg : SubStorePalette.card)
            .overlay {
              RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
                .strokeBorder(
                  active ? SubStorePalette.control.opacity(0.45) : SubStorePalette.line,
                  lineWidth: SubStoreMetrics.Size.hairline
                )
            }
        }
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .accessibilityIdentifier("快捷配置控件-\(key.rawValue)")
    }
  }

  private func activeSubtitle(for key: QuickSettingOptionKey, value: String) -> String {
    key.choices.first { $0.value == value }?.title ?? value
  }

  private func performAnimated(_ work: () -> Void) {
    if reduceMotion {
      work()
    } else {
      withAnimation(.easeOut(duration: 0.16)) {
        work()
      }
    }
  }
}
