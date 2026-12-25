import SwiftUI

/// 标签变更影响范围预览面板（对齐 Web `2.35.0` `TagImpactPreview.vue`）：
/// - 展示受影响条目总数与组合订阅 `subscriptionTags` 关联引用计数；
/// - 警示高亮组合订阅成员增减与连带受影响分享；
/// - 按后端五模块分组展示受影响条目折叠列表（<= 8 项自动展开）；
/// - 支持 `TAG_IMPACT_CHANGED` 冲突提醒、加载中与失败重试。
struct TagImpactPreviewView: View {
  let state: TagManagerController.PreviewState
  var isDeleting: Bool = false
  var conflictNotice: String?
  var isLegacyEstimate: Bool = false
  let onRetry: () -> Void

  @State private var expandedScopes = Set<BackendTagScope>()

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let conflictNotice, !conflictNotice.isEmpty {
        SubStoreBanner(tone: .warn, systemImage: "exclamationmark.triangle.fill") {
          Text(verbatim: conflictNotice)
        }
      }

      switch state {
      case .idle:
        EmptyView()

      case .loading:
        HStack(spacing: 8) {
          ProgressView()
            .controlSize(.small)
          Text(L10n.tr("正在获取影响范围…"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .subStoreCard(padding: 12)

      case .failed(let message):
        HStack(spacing: 10) {
          Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(SubStorePalette.dangerStrong)
          VStack(alignment: .leading, spacing: 2) {
            Text(L10n.tr("无法获取影响范围，请重试。"))
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.dangerStrong)
            if !message.isEmpty {
              Text(verbatim: message)
                .font(SubStoreTypography.tag)
                .foregroundStyle(SubStorePalette.ink3)
                .lineLimit(2)
            }
          }
          Spacer(minLength: 4)
          Button(L10n.tr("重试"), action: onRetry)
            .buttonStyle(.secondary(.small))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .subStoreCard(padding: 12)

      case .loaded(let impact):
        impactContent(impact)
          .onAppear {
            syncDefaultExpansion(for: impact)
          }
          .onChange(of: impact) { _, next in
            syncDefaultExpansion(for: next)
          }
      }
    }
  }

  private func impactContent(_ impact: TagImpact) -> some View {
    let refCount = impact.subscriptionTagReferenceCount

    return ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text(summaryText(for: impact))
            .font(SubStoreTypography.scaled(12.5, .medium, relativeTo: .footnote))
            .foregroundStyle(isDeleting ? SubStorePalette.dangerStrong : SubStorePalette.ink)

          if refCount > 0 {
            Text(L10n.tr("（含 %lld 个组合订阅的关联订阅标签）", refCount))
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
          }

          Spacer(minLength: 0)

          if isLegacyEstimate {
            KindTag(L10n.tr("本地估算"))
          }
        }

        if !impact.collections.isEmpty {
          VStack(alignment: .leading, spacing: 8) {
            Label(
              L10n.tr("以下组合订阅的成员将变化"),
              systemImage: "exclamationmark.triangle.fill"
            )
            .font(SubStoreTypography.scaled(12, .semibold, relativeTo: .caption))
            .foregroundStyle(SubStorePalette.dangerStrong)

            ForEach(impact.collections, id: \.name) { collection in
              VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: collection.name)
                  .font(SubStoreTypography.scaled(12.5, .semibold, relativeTo: .footnote))
                  .foregroundStyle(SubStorePalette.ink)

                if !collection.added.isEmpty {
                  Text(L10n.tr("新增订阅：%@", collection.added.joined(separator: ", ")))
                    .font(SubStoreTypography.facts)
                    .foregroundStyle(SubStorePalette.success)
                }

                if !collection.removed.isEmpty {
                  Text(L10n.tr("移除订阅：%@", collection.removed.joined(separator: ", ")))
                    .font(SubStoreTypography.facts)
                    .foregroundStyle(SubStorePalette.dangerStrong)
                }

                if !collection.shares.isEmpty {
                  Text(
                    L10n.tr(
                      "同时影响 %lld 个分享（%@）",
                      collection.shares.count,
                      collection.shares.joined(separator: ", ")
                    )
                  )
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.warning)
                }
              }
              .padding(.leading, 4)
            }
          }
          .padding(10)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(
            SubStorePalette.dangerTint,
            in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.control, style: .continuous)
              .strokeBorder(
                SubStorePalette.dangerBorder,
                lineWidth: SubStoreMetrics.Size.hairline
              )
          }
        }

        if !impact.groupedItems.isEmpty {
          VStack(alignment: .leading, spacing: 6) {
            ForEach(impact.groupedItems, id: \.scope) { group in
              DisclosureGroup(
                isExpanded: Binding(
                  get: { expandedScopes.contains(group.scope) },
                  set: { expanded in
                    if expanded {
                      expandedScopes.insert(group.scope)
                    } else {
                      expandedScopes.remove(group.scope)
                    }
                  }
                )
              ) {
                VStack(alignment: .leading, spacing: 3) {
                  ForEach(Array(group.names.enumerated()), id: \.offset) { _, name in
                    Text(verbatim: name)
                      .font(SubStoreTypography.facts)
                      .foregroundStyle(SubStorePalette.ink2)
                      .lineLimit(2)
                      .frame(maxWidth: .infinity, alignment: .leading)
                  }
                }
                .padding(.top, 4)
                .padding(.leading, 8)
              } label: {
                HStack(spacing: 6) {
                  Text(verbatim: group.scope.title)
                    .font(SubStoreTypography.scaled(12.5, .medium, relativeTo: .footnote))
                    .foregroundStyle(SubStorePalette.ink)
                  Text(verbatim: "(\(group.names.count))")
                    .font(SubStoreTypography.tag)
                    .monospacedDigit()
                    .foregroundStyle(SubStorePalette.ink3)
                }
              }
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(maxHeight: 220)
    .subStoreCard(padding: 12)
  }

  private func summaryText(for impact: TagImpact) -> String {
    if isDeleting {
      return L10n.tr("预计将从 %lld 个条目中移除该标签", impact.items.count)
    }
    return L10n.tr("预计将更新 %lld 个条目", impact.items.count)
  }

  private func syncDefaultExpansion(for impact: TagImpact) {
    if impact.items.count <= 8 {
      expandedScopes = Set(impact.groupedItems.map(\.scope))
    } else {
      expandedScopes = []
    }
  }
}
