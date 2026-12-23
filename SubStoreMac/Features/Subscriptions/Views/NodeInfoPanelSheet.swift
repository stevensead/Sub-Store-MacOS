import SwiftUI

/// 桌面节点详情面板（GeoIP 查询 + 分享链接/二维码 + 语法高亮原始 JSON 复制）：
/// - 调用 `store.nodeInfo(node)` 自动拉取 GeoIP 归属与节点分享链接；
/// - 使用 `SubStoreCodeView` 呈现带行号、语法高亮与搜索过滤的原始 JSON。
struct NodeInfoPanelSheet: View {
  enum Tab: String, CaseIterable, Identifiable, Sendable {
    case overview
    case geoIP
    case json

    var id: Self { self }

    var title: String {
      switch self {
      case .overview: L10n.tr("节点概览")
      case .geoIP: L10n.tr("GeoIP 归属")
      case .json: L10n.tr("原始 JSON")
      }
    }
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(AppNotificationCenter.self) private var notifications

  let node: JSONValue
  let title: String
  let store: SubscriptionsStore

  @State private var tab = Tab.overview
  @State private var nodeInfo: NodeInfoResult?
  @State private var errorMessage: String?
  @State private var loadRequestID = 0
  @State private var jsonSearchText = ""
  @State private var wrapsJSONLines = true

  private var headerSubtitle: String {
    let type = PreviewNodeComparison.type(of: node).uppercased()
    let endpoint = PreviewNodeComparison.endpoint(of: node)
    return endpoint.isEmpty ? type : "\(type) · \(endpoint)"
  }

  private var capabilityFlags: [String] {
    PreviewNodeTableRow.capabilities(for: node)
  }

  private var nodeRows: [NodeInfoPanelRow] {
    NodeInfoPanelContract.nodeRows(from: node)
  }

  private var networkRows: [NodeInfoPanelRow] {
    guard let nodeInfo else { return [] }
    return NodeInfoPanelContract.networkRows(from: nodeInfo.info)
  }

  private var formattedNode: String {
    NodeInfoPanelContract.formatted(node, pretty: true)
  }

  private var filteredJSON: String {
    NodeInfoPanelContract.filteredJSON(for: node, query: jsonSearchText)
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar

      Divider()
        .overlay(SubStorePalette.line)

      SubStoreSegmented(
        selection: $tab,
        options: Tab.allCases,
        small: true
      ) { item in
        Text(verbatim: item.title)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 10)
      .background(SubStorePalette.desk)
      .accessibilityIdentifier("节点详情分段")

      Divider()
        .overlay(SubStorePalette.line)

      Group {
        switch tab {
        case .overview:
          ScrollView {
            overviewContent
              .padding(18)
          }
        case .geoIP:
          ScrollView {
            geoIPContent
              .padding(18)
          }
        case .json:
          jsonContent
            .padding(18)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(SubStorePalette.desk)
    }
    .frame(minWidth: 580, idealWidth: 640, minHeight: 520, idealHeight: 580)
    .subStoreModalGlassBackground(fallbackColor: SubStorePalette.solidDesk)
    .overlay(alignment: .bottom) {
      SubStoreToastHost(bottomPadding: 14)
    }
    .task(id: loadRequestID) {
      await loadNodeInfo()
    }
  }

  private var headerBar: some View {
    HStack(spacing: 12) {
      SubStoreTile(systemImage: "network", tone: .blue, size: .small)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: title)
          .font(SubStoreTypography.navTitle)
          .foregroundStyle(SubStorePalette.ink)
          .lineLimit(1)
        Text(verbatim: headerSubtitle)
          .font(SubStoreTypography.code)
          .foregroundStyle(SubStorePalette.ink3)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      Button {
        ClipboardService.copy(formattedNode)
        notifications.show(title: L10n.tr("原始 JSON 已复制"), kind: .success, channel: "node.copy")
      } label: {
        Label(L10n.tr("复制 JSON"), systemImage: "curlybraces")
      }
      .buttonStyle(.quiet(.small))

      Button(L10n.tr("关闭")) {
        dismiss()
      }
      .buttonStyle(.secondary(.small))
      .keyboardShortcut(.cancelAction)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
    .background(SubStorePalette.card)
  }

  // MARK: - 1. 节点概览

  private var overviewContent: some View {
    VStack(alignment: .leading, spacing: 14) {
      overviewCoreCard

      if let shareURL = nodeInfo?.shareURL, !shareURL.isEmpty {
        shareLinkCard(shareURL)
      }

      if !nodeRows.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.tr("扩展字段"))
            .font(SubStoreTypography.section)
            .foregroundStyle(SubStorePalette.ink3)
            .padding(.horizontal, 6)

          groupedRowsCard(nodeRows)
        }
      }
    }
    .accessibilityIdentifier("节点原始信息")
  }

  private var overviewCoreCard: some View {
    let endpointText = PreviewNodeComparison.endpoint(of: node)
    let rows: [(String, String)] = [
      (L10n.tr("节点名称"), PreviewNodeComparison.name(of: node)),
      (L10n.tr("协议类型"), PreviewNodeComparison.type(of: node).uppercased()),
      (L10n.tr("服务器与端口"), endpointText.isEmpty ? L10n.tr("未提供") : endpointText),
    ]

    return VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
        keyValueRow(
          key: row.0,
          value: row.1,
          first: index == 0,
          last: capabilityFlags.isEmpty && index == rows.count - 1
        )
      }
      if !capabilityFlags.isEmpty {
        HStack {
          Text(L10n.tr("特性支持"))
            .font(SubStoreTypography.facts.weight(.medium))
            .foregroundStyle(SubStorePalette.ink)
          Spacer(minLength: 8)
          HStack(spacing: 5) {
            ForEach(capabilityFlags, id: \.self) { flag in
              KindTag(verbatim: flag)
            }
          }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(FormCardSlice(first: false, last: true))
      }
    }
  }

  private func shareLinkCard(_ shareURL: String) -> some View {
    HStack(alignment: .center, spacing: 16) {
      QRCodeImage(
        value: shareURL,
        maximumDimension: 132,
        accessibilityLabel: L10n.tr("节点分享链接二维码")
      )

      VStack(alignment: .leading, spacing: 8) {
        Text(L10n.tr("节点分享链接"))
          .font(SubStoreTypography.section)
          .foregroundStyle(SubStorePalette.ink3)

        Text(verbatim: shareURL)
          .font(SubStoreTypography.code)
          .foregroundStyle(SubStorePalette.ink2)
          .textSelection(.enabled)
          .lineLimit(4)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(9)
          .background(
            SubStorePalette.codeBlock,
            in: RoundedRectangle(
              cornerRadius: SubStoreMetrics.Radius.smallButton, style: .continuous)
          )

        Button {
          ClipboardService.copy(shareURL)
          notifications.show(title: L10n.tr("节点分享链接已复制"), kind: .success, channel: "node.copy")
        } label: {
          Label(L10n.tr("复制分享链接"), systemImage: "doc.on.doc")
        }
        .buttonStyle(.primary(.small))
      }
    }
    .subStoreCard(padding: 14)
  }

  // MARK: - 2. GeoIP 归属

  @ViewBuilder
  private var geoIPContent: some View {
    ZStack {
      if let nodeInfo {
        VStack(alignment: .leading, spacing: 14) {
          if networkRows.isEmpty {
            EmptyStateCard(
              systemImage: "globe",
              title: L10n.tr("暂无 GeoIP 归属信息"),
              message: L10n.tr("后端未返回该节点的归属与网络探测字段。")
            )
          } else {
            groupedRowsCard(networkRows)
          }

          if let shareURL = nodeInfo.shareURL, !shareURL.isEmpty {
            shareLinkCard(shareURL)
          }
        }
        .accessibilityIdentifier("节点网络信息内容")
        .transition(.opacity)
      } else if let errorMessage {
        EmptyStateCard(
          systemImage: "exclamationmark.triangle",
          title: L10n.tr("GeoIP 查询失败"),
          message: "\(errorMessage)",
          tone: .bad,
          actionTitle: L10n.tr("重试查询"),
          actionSystemImage: "arrow.clockwise"
        ) {
          loadRequestID += 1
        }
        .accessibilityIdentifier("重试节点网络信息")
        .transition(.opacity)
      } else {
        MacCardRowsSkeleton(
          rowCount: 5,
          accessibilityLabelText: L10n.tr("正在查询节点 GeoIP 归属信息")
        )
        .transition(.opacity)
      }
    }
    .subStoreContentReveal(value: nodeInfo != nil ? 2 : (errorMessage != nil ? 1 : 0))
  }

  // MARK: - 3. 原始 JSON 语法高亮

  private var jsonContent: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        SubStoreSearchField(L10n.tr("按行过滤 JSON 字段或值"), text: $jsonSearchText, desk: true)

        Button {
          wrapsJSONLines.toggle()
        } label: {
          Image(
            systemName: wrapsJSONLines ? "text.word.spacing" : "arrow.left.and.right.text.vertical"
          )
          .font(SubStoreTypography.icon(13.5, .medium))
        }
        .buttonStyle(.quiet(.small))
        .help(wrapsJSONLines ? L10n.tr("切换为横向滚动") : L10n.tr("切换为自动换行"))

        Button {
          ClipboardService.copy(formattedNode)
          notifications.show(title: L10n.tr("原始 JSON 已复制"), kind: .success, channel: "node.copy")
        } label: {
          Label(L10n.tr("复制 JSON"), systemImage: "doc.on.doc")
        }
        .buttonStyle(.primary(.small))
        .accessibilityIdentifier("复制 JSON")
      }

      SubStoreCodeView(
        text: filteredJSON,
        language: .json,
        searchQuery: jsonSearchText,
        wrapsLines: wrapsJSONLines,
        contentAccessibilityIdentifier: "节点 JSON 内容"
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .clipShape(RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
          .strokeBorder(SubStorePalette.line, lineWidth: SubStoreMetrics.Size.hairline)
      }
    }
  }

  // MARK: - 辅助组件与网络查询

  private func groupedRowsCard(_ rows: [NodeInfoPanelRow]) -> some View {
    VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.element.key) { index, row in
        keyValueRow(
          key: row.key,
          value: NodeInfoPanelContract.displayText(for: row.value),
          first: index == 0,
          last: index == rows.count - 1
        )
      }
    }
  }

  private func keyValueRow(
    key: String,
    value: String,
    first: Bool,
    last: Bool
  ) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(verbatim: key)
        .font(SubStoreTypography.facts.weight(.medium))
        .foregroundStyle(SubStorePalette.ink)
        .layoutPriority(1)
      Spacer(minLength: 8)
      Text(verbatim: value)
        .font(SubStoreTypography.code)
        .foregroundStyle(SubStorePalette.ink2)
        .multilineTextAlignment(.trailing)
        .textSelection(.enabled)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(FormCardSlice(first: first, last: last))
    .overlay(alignment: .bottom) {
      if !last {
        Rectangle()
          .fill(SubStorePalette.line)
          .frame(height: SubStoreMetrics.Size.hairline)
          .padding(.leading, 14)
      }
    }
  }

  private func loadNodeInfo() async {
    nodeInfo = nil
    errorMessage = nil
    do {
      nodeInfo = try await store.nodeInfo(node)
    } catch is CancellationError {
      return
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}
