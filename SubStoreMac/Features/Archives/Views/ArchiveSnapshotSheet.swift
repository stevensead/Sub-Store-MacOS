import SwiftUI

/// macOS 归档快照详情弹窗：
/// - 调用 `ArchiveService.detail` 拉取完整快照；
/// - 通过 `SubStoreCodeView` 语法高亮展示格式化 JSON，支持自动换行切换、一键复制与恢复联动 `ResourceSyncBus`。
struct ArchiveSnapshotSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppNotificationCenter.self) private var notifications
  @Environment(ResourceSyncBus.self) private var syncBus

  let entry: ArchiveEntry
  let store: ArchivesStore

  @State private var detailedEntry: ArchiveEntry?
  @State private var isLoading = true
  @State private var loadError: String?
  @State private var isRestoring = false
  @State private var wrapsLines = false

  private var resolvedEntry: ArchiveEntry {
    detailedEntry ?? entry
  }

  private var formattedJSON: String {
    ArchivesStore.formattedSnapshotJSON(for: resolvedEntry)
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar

      VStack(alignment: .leading, spacing: 14) {
        metaSummaryRow

        ZStack {
          if isLoading {
            MacCodeLinesSkeleton(
              lineCount: 12,
              cardStyle: true,
              accessibilityLabelText: L10n.tr("正在加载归档快照")
            )
            .transition(.opacity)
          } else if let loadError {
            EmptyStateCard(
              systemImage: "exclamationmark.triangle",
              title: L10n.tr("快照加载失败"),
              message: "\(loadError)",
              tone: .bad,
              actionTitle: L10n.tr("重试"),
              actionSystemImage: "arrow.clockwise"
            ) {
              Task { await loadDetail() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
          } else {
            VStack(alignment: .leading, spacing: 8) {
              HStack(spacing: 8) {
                Text(L10n.tr("快照 JSON"))
                  .font(SubStoreTypography.section)
                  .foregroundStyle(SubStorePalette.ink2)

                Spacer()

                Text(verbatim: L10n.tr("%lld 行", formattedJSON.split(separator: "\n").count))
                  .font(SubStoreTypography.facts)
                  .monospacedDigit()
                  .foregroundStyle(SubStorePalette.ink3)

                Button {
                  wrapsLines.toggle()
                } label: {
                  Label(
                    wrapsLines ? L10n.tr("横向滚动") : L10n.tr("自动换行"),
                    systemImage: wrapsLines
                      ? "arrow.left.and.right.text.vertical"
                      : "text.word.spacing"
                  )
                }
                .buttonStyle(.secondary(.small))
                .accessibilityIdentifier("归档快照切换换行")
              }

              SubStoreCodeView(
                text: formattedJSON,
                language: .json,
                wrapsLines: wrapsLines,
                contentAccessibilityIdentifier: "归档快照JSON内容"
              )
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .clipShape(
                RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.card, style: .continuous)
              )
              .overlay {
                RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.card, style: .continuous)
                  .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
              }
            }
            .transition(.opacity)
          }
        }
        .subStoreContentReveal(value: isLoading ? 0 : (loadError != nil ? 1 : 2))
      }
      .padding(20)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(SubStorePalette.desk)

      FormBottomActionBar {
        Button {
          ClipboardService.copy(formattedJSON)
          notifications.show(
            title: L10n.tr("快照 JSON 已复制"),
            kind: .success,
            channel: "archives.snapshot.copy"
          )
        } label: {
          Label(L10n.tr("复制快照 JSON"), systemImage: "doc.on.doc")
        }
        .buttonStyle(.secondary(.regular))
        .disabled(isLoading || loadError != nil)
        .accessibilityIdentifier("复制快照JSON")

        Spacer()

        Button(L10n.tr("关闭")) {
          dismiss()
        }
        .buttonStyle(.quiet(.regular))
        .keyboardShortcut(.cancelAction)

        Button {
          Task { await restoreArchive() }
        } label: {
          if isRestoring {
            ProgressView()
              .controlSize(.small)
          } else {
            Label(L10n.tr("恢复此归档"), systemImage: "arrow.uturn.backward")
          }
        }
        .buttonStyle(.primary(.regular))
        .disabled(isRestoring)
        .accessibilityIdentifier("恢复此归档")
      }
    }
    .frame(minWidth: 640, idealWidth: 740, minHeight: 520, idealHeight: 620)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 58)
    }
    .task {
      await loadDetail()
    }
  }

  private var headerBar: some View {
    HStack(spacing: 12) {
      SubStoreTile(systemImage: resolvedEntry.itemType.systemImage, tone: .blue, size: .regular)

      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: resolvedEntry.displayTitle)
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
        Text(verbatim: archivedDateNote)
          .font(SubStoreTypography.facts)
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
      }

      Spacer()
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 14)
    .background(SubStorePalette.card)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(SubStorePalette.line)
        .frame(height: SubStoreMetrics.Size.hairline)
    }
  }

  private var metaSummaryRow: some View {
    HStack(spacing: 8) {
      KindTag(verbatim: resolvedEntry.sourceDescription)

      if let name = resolvedEntry.name, !name.isEmpty, name != resolvedEntry.displayTitle {
        Text(verbatim: name)
          .font(SubStoreTypography.code)
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
      }

      Spacer(minLength: 4)

      if let tags = resolvedEntry.tag, !tags.isEmpty {
        HStack(spacing: 6) {
          ForEach(tags.prefix(5), id: \.self) { tag in
            KindTag(verbatim: tag)
          }
        }
      }
    }
  }

  private var archivedDateNote: String {
    guard let date = resolvedEntry.archivedDate else { return resolvedEntry.sourceDescription }
    let formatted = date.formatted(
      Date.FormatStyle(date: .abbreviated, time: .shortened)
        .locale(AppLocalization.currentLocale)
    )
    return L10n.tr("归档于 %@", formatted)
  }

  private func loadDetail() async {
    isLoading = true
    loadError = nil
    do {
      detailedEntry = try await store.detail(for: entry)
      isLoading = false
    } catch {
      loadError = error.localizedDescription
      isLoading = false
    }
  }

  private func restoreArchive() async {
    isRestoring = true
    defer { isRestoring = false }
    if await store.restore(resolvedEntry) {
      ArchivesStore.notifySyncBus(syncBus, for: resolvedEntry.itemType)
      notifications.show(
        title: L10n.tr("已恢复「%@」", resolvedEntry.displayTitle),
        kind: .success,
        channel: "archives.restore"
      )
      dismiss()
    }
  }
}
