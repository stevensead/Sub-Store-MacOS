import SwiftUI

/// 11 类非脚本节点处理器的桌面内联表单视图：
/// - 直接绑定 `$process`（无需二级弹窗），通过 `OperatorArgumentsContract` 实时无损同步；
/// - 本地维护稳定 `visualDraft` 以保持正则规则行等动态列表的 `UUID` 焦点稳定，外部 JSON 改动时自动反向同步；
/// - 严格保留后端未知扩展字段（`preservedArguments`）绝不丢失。
struct InlineOperatorFormView: View {
  @Binding var process: SubscriptionProcess

  @State private var visualDraft: OperatorVisualDraft
  @State private var lastSyncedArgs: JSONValue?

  init(process: Binding<SubscriptionProcess>) {
    _process = process
    let initial = OperatorArgumentsContract.draft(from: process.wrappedValue)
    _visualDraft = State(initialValue: initial)
    _lastSyncedArgs = State(initialValue: process.wrappedValue.args)
  }

  var body: some View {
    Group {
      switch visualDraft {
      case .flag:
        InlineFlagOperatorForm(
          draft: Binding(
            get: {
              if case .flag(let value) = visualDraft { return value }
              return FlagOperatorDraft()
            },
            set: { commitDraft(.flag($0)) }
          )
        )
      case .sort:
        InlineSortOperatorForm(
          draft: Binding(
            get: {
              if case .sort(let value) = visualDraft { return value }
              return SortOperatorDraft()
            },
            set: { commitDraft(.sort($0)) }
          )
        )
      case .resolveDomain:
        InlineResolveDomainOperatorForm(
          draft: Binding(
            get: {
              if case .resolveDomain(let value) = visualDraft { return value }
              return ResolveDomainOperatorDraft()
            },
            set: { commitDraft(.resolveDomain($0)) }
          )
        )
      case .regionFilter:
        InlineRegionFilterForm(
          draft: Binding(
            get: {
              if case .regionFilter(let value) = visualDraft { return value }
              return RegionFilterDraft()
            },
            set: { commitDraft(.regionFilter($0)) }
          )
        )
      case .typeFilter:
        InlineTypeFilterForm(
          draft: Binding(
            get: {
              if case .typeFilter(let value) = visualDraft { return value }
              return TypeFilterDraft()
            },
            set: { commitDraft(.typeFilter($0)) }
          )
        )
      case .regexFilter:
        InlineRegexFilterForm(
          draft: Binding(
            get: {
              if case .regexFilter(let value) = visualDraft { return value }
              return RegexFilterDraft()
            },
            set: { commitDraft(.regexFilter($0)) }
          )
        )
      case .regexSort:
        InlineRegexSortOperatorForm(
          draft: Binding(
            get: {
              if case .regexSort(let value) = visualDraft { return value }
              return RegexSortOperatorDraft()
            },
            set: { commitDraft(.regexSort($0)) }
          )
        )
      case .regexDelete:
        InlineRegexDeleteOperatorForm(
          draft: Binding(
            get: {
              if case .regexDelete(let value) = visualDraft { return value }
              return RegexDeleteOperatorDraft()
            },
            set: { commitDraft(.regexDelete($0)) }
          )
        )
      case .regexRename:
        InlineRegexRenameOperatorForm(
          draft: Binding(
            get: {
              if case .regexRename(let value) = visualDraft { return value }
              return RegexRenameOperatorDraft()
            },
            set: { commitDraft(.regexRename($0)) }
          )
        )
      case .handleDuplicate:
        InlineHandleDuplicateOperatorForm(
          draft: Binding(
            get: {
              if case .handleDuplicate(let value) = visualDraft { return value }
              return HandleDuplicateOperatorDraft()
            },
            set: { commitDraft(.handleDuplicate($0)) }
          )
        )
      case .addProxiesFromSubscription:
        InlineAddProxiesFromSubscriptionForm(
          draft: Binding(
            get: {
              if case .addProxiesFromSubscription(let value) = visualDraft { return value }
              return AddProxiesFromSubscriptionDraft()
            },
            set: { commitDraft(.addProxiesFromSubscription($0)) }
          )
        )
      case .unsupported:
        SubStoreBanner(tone: .blue, systemImage: "puzzlepiece.extension") {
          Text(L10n.tr("检测到后端扩展处理器「%@」，请切换到卡片顶栏「JSON」模式编辑参数。", process.type))
        }
      }
    }
    .onChange(of: process.args) { _, newArgs in
      guard newArgs != lastSyncedArgs else { return }
      lastSyncedArgs = newArgs
      visualDraft = OperatorArgumentsContract.draft(type: process.type, args: newArgs)
    }
  }

  private func commitDraft(_ next: OperatorVisualDraft) {
    visualDraft = next
    let updated = OperatorArgumentsContract.applying(next, to: process)
    lastSyncedArgs = updated.args
    process = updated
  }
}

// MARK: - 内联轻量分组容器

private struct InlineFormBlock<Trailing: View, Content: View>: View {
  let title: String
  var footnote: String?
  @ViewBuilder var trailing: Trailing
  @ViewBuilder var content: Content

  init(
    _ title: String,
    footnote: String? = nil,
    @ViewBuilder trailing: () -> Trailing,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.footnote = footnote
    self.trailing = trailing()
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text(verbatim: title)
          .font(SubStoreTypography.facts.weight(.semibold))
          .foregroundStyle(SubStorePalette.ink2)
        Spacer(minLength: 8)
        trailing
      }

      content

      if let footnote, !footnote.isEmpty {
        Text(verbatim: footnote)
          .font(SubStoreTypography.tag)
          .foregroundStyle(SubStorePalette.ink3)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

extension InlineFormBlock where Trailing == EmptyView {
  init(
    _ title: String,
    footnote: String? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.init(title, footnote: footnote, trailing: { EmptyView() }, content: content)
  }
}

// MARK: - 1. Flag Operator

private struct InlineFlagOperatorForm: View {
  @Binding var draft: FlagOperatorDraft

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 16) {
        InlineFormBlock(L10n.tr("操作模式")) {
          SubStoreSegmented(
            selection: $draft.mode,
            options: FlagOperatorDraft.Mode.allCases,
            small: true
          ) { mode in
            Text(verbatim: mode.title)
          }
          .frame(maxWidth: 260)
          .accessibilityIdentifier("旗帜操作模式分段")
        }

        if draft.mode == .add {
          InlineFormBlock(L10n.tr("台湾地区旗帜显示")) {
            SubStoreSegmented(
              selection: $draft.tw,
              options: FlagOperatorDraft.TaiwanFlag.allCases,
              small: true
            ) { option in
              Text(verbatim: option.title)
            }
            .frame(maxWidth: 300)
            .accessibilityIdentifier("台湾旗帜替换分段")
          }
        }

        Spacer(minLength: 0)
      }

      Text(L10n.tr("自动识别节点名称中的国家或地区关键词，并统一添加或移除 Emoji 国旗前缀。"))
        .font(SubStoreTypography.tag)
        .foregroundStyle(SubStorePalette.ink3)
    }
  }
}

// MARK: - 2. Sort Operator

private struct InlineSortOperatorForm: View {
  @Binding var draft: SortOperatorDraft

  private let columns = [
    GridItem(.flexible(), spacing: 10),
    GridItem(.flexible(), spacing: 10),
    GridItem(.flexible(), spacing: 10),
  ]

  var body: some View {
    InlineFormBlock(
      L10n.tr("排序方式"),
      footnote: L10n.tr("对当前管线中的全部节点重新排序；如需按特定地区优先排序，请使用「正则排序」。")
    ) {
      LazyVGrid(columns: columns, spacing: 10) {
        ForEach(SortOperatorDraft.Order.allCases) { order in
          let selected = draft.order == order
          let shape = RoundedRectangle(
            cornerRadius: SubStoreMetrics.Radius.regularTile,
            style: .continuous
          )
          Button {
            draft.order = order
          } label: {
            HStack(spacing: 8) {
              Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(SubStoreTypography.icon(15, .medium))
                .foregroundStyle(selected ? SubStorePalette.control : SubStorePalette.faint)
              VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: order.title)
                  .font(SubStoreTypography.body.weight(selected ? .semibold : .medium))
                  .foregroundStyle(SubStorePalette.ink)
                Text(verbatim: order.subtitle)
                  .font(SubStoreTypography.tag)
                  .foregroundStyle(SubStorePalette.ink3)
                  .lineLimit(1)
              }
              Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
              shape.fill(
                selected ? SubStorePalette.controlTint : SubStorePalette.subtle.opacity(0.65)
              )
              .overlay {
                shape.strokeBorder(
                  selected ? SubStorePalette.control.opacity(0.55) : SubStorePalette.lineSubtle,
                  lineWidth: selected ? 1 : SubStoreMetrics.Size.hairline
                )
              }
            }
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(selected ? .isSelected : [])
          .accessibilityIdentifier("节点排序选项-\(order.rawValue)")
        }
      }
    }
  }
}

// MARK: - 3. Resolve Domain Operator

private struct InlineResolveDomainOperatorForm: View {
  @Binding var draft: ResolveDomainOperatorDraft

  private let metricColumns = [
    GridItem(.flexible(), spacing: 10),
    GridItem(.flexible(), spacing: 10),
    GridItem(.flexible(), spacing: 10),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if draft.hasIPAPIIPv6Conflict {
        SubStoreBanner(tone: .warn, systemImage: "exclamationmark.triangle.fill") {
          Text(L10n.tr("IP-API 不支持 IPv6 解析，请更换其他 DNS 提供商或切换解析类型为 IPv4。"))
        }
        .accessibilityIdentifier("域名解析IPAPI警告")
      }

      InlineFormBlock(L10n.tr("DNS 提供商")) {
        SubStoreFlowLayout(horizontalSpacing: 7, verticalSpacing: 8) {
          ForEach(ResolveDomainOperatorDraft.Provider.allCases) { provider in
            SubStoreFilterChip(
              Text(verbatim: provider.title),
              selected: draft.provider == provider
            ) {
              draft.provider = provider
            }
            .accessibilityIdentifier("域名解析服务商-\(provider.rawValue)")
          }
        }

        if draft.provider == .custom {
          VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr("自定义 DNS 地址（支持 DoH / DoT / TCP / UDP，每行一条）"))
              .font(SubStoreTypography.tag)
              .foregroundStyle(SubStorePalette.ink3)
            TextField(
              text: $draft.url,
              prompt: Text("https://1.1.1.1/dns-query\nhttps://223.5.5.5/dns-query")
                .foregroundStyle(SubStorePalette.ink3),
              axis: .vertical
            ) {
              Text(L10n.tr("自定义 DNS 地址"))
            }
            .textFieldStyle(.roundedBorder)
            .font(SubStoreTypography.code)
            .lineLimit(2...5)
            .autocorrectionDisabled()
            .accessibilityIdentifier("自定义DNS地址")

            HStack(spacing: 16) {
              Toggle(
                L10n.tr("跳过 TLS 证书验证"),
                isOn: Binding(
                  get: { draft.tlsSkipCertVerify == .enabled },
                  set: { draft.tlsSkipCertVerify = $0 ? .enabled : .disabled }
                )
              )
              .toggleStyle(.soft)
              .accessibilityIdentifier("域名解析跳过TLS验证")

              Spacer(minLength: 8)

              HStack(spacing: 8) {
                Text(L10n.tr("DNS 并发数"))
                  .font(SubStoreTypography.facts)
                  .foregroundStyle(SubStorePalette.ink2)
                TextField(L10n.tr("默认"), text: $draft.dnsConcurrency)
                  .textFieldStyle(.roundedBorder)
                  .multilineTextAlignment(.trailing)
                  .frame(width: 96)
                  .accessibilityIdentifier("域名解析DNS并发")
              }
            }
          }
          .padding(10)
          .background(
            SubStorePalette.subtle.opacity(0.6),
            in: RoundedRectangle(
              cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
          )
        }
      }

      Divider().overlay(SubStorePalette.lineSubtle)

      InlineFormBlock(
        L10n.tr("解析与缓存策略"),
        footnote: L10n.tr("选择 IPv6 解析时会自动兼容转换 NATMap 的 IP4P 地址记录。")
      ) {
        HStack(spacing: 14) {
          SubStoreSegmented(
            selection: $draft.type,
            options: ResolveDomainOperatorDraft.RecordType.allCases,
            small: true
          ) { recordType in
            Text(verbatim: recordType.title)
          }
          .frame(width: 170)
          .accessibilityIdentifier("域名解析类型分段")

          HStack(spacing: 6) {
            Text(L10n.tr("过滤结果"))
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
            SubStoreMenuSelect(
              selection: $draft.filter,
              options: ResolveDomainOperatorDraft.FilterMode.allCases,
              maxWidth: 168,
              label: \.title
            )
            .accessibilityIdentifier("域名解析过滤策略")
          }

          Toggle(
            L10n.tr("启用解析缓存"),
            isOn: Binding(
              get: { draft.cache == .enabled },
              set: { draft.cache = $0 ? .enabled : .disabled }
            )
          )
          .toggleStyle(.soft)
          .accessibilityIdentifier("域名解析缓存开关")

          if draft.cache == .enabled {
            HStack(spacing: 6) {
              Text("TTL")
                .font(SubStoreTypography.facts)
                .foregroundStyle(SubStorePalette.ink3)
              TextField(L10n.tr("默认"), text: $draft.cacheTtl)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 84)
                .accessibilityIdentifier("域名解析缓存TTL")
            }
          }

          Spacer(minLength: 0)
        }
      }

      InlineFormBlock(L10n.tr("高级网络参数（可选，留空由后端采用默认策略）")) {
        LazyVGrid(columns: metricColumns, spacing: 10) {
          inlineField(L10n.tr("EDNS 客户端 IP")) {
            TextField(L10n.tr("如 223.6.6.6"), text: $draft.edns)
              .textFieldStyle(.roundedBorder)
              .font(SubStoreTypography.code)
              .autocorrectionDisabled()
              .accessibilityIdentifier("域名解析EDNS")
          }

          inlineField(L10n.tr("节点并发数")) {
            TextField(L10n.tr("默认"), text: $draft.concurrency)
              .textFieldStyle(.roundedBorder)
          }

          inlineField(L10n.tr("超时时间 (ms)")) {
            TextField(L10n.tr("默认"), text: $draft.timeout)
              .textFieldStyle(.roundedBorder)
          }
        }
      }
    }
  }

  private func inlineField<Field: View>(
    _ label: String,
    @ViewBuilder field: () -> Field
  ) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(verbatim: label)
        .font(SubStoreTypography.tag)
        .foregroundStyle(SubStorePalette.ink3)
      field()
    }
  }
}

// MARK: - 4. Region Filter

private struct InlineRegionFilterForm: View {
  @Binding var draft: RegionFilterDraft

  private let columns = [
    GridItem(.flexible(minimum: 150), spacing: 8),
    GridItem(.flexible(minimum: 150), spacing: 8),
    GridItem(.flexible(minimum: 150), spacing: 8),
    GridItem(.flexible(minimum: 150), spacing: 8),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        SubStoreSegmented(
          selection: $draft.keep,
          options: [true, false],
          small: true
        ) { keep in
          Text(keep ? L10n.tr("保留匹配节点") : L10n.tr("移除匹配节点"))
        }
        .frame(width: 240)
        .accessibilityIdentifier("区域过滤模式分段")

        Text(L10n.tr("已选 %lld 项", draft.values.count))
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)

        Spacer(minLength: 8)

        Button(L10n.tr("全选")) { draft.selectAllPresets() }
          .buttonStyle(.secondary(.small))
        Button(L10n.tr("反选")) { draft.invertPresets() }
          .buttonStyle(.secondary(.small))
        Button(L10n.tr("清空")) { draft.clearPresets() }
          .buttonStyle(.secondary(.small))
          .disabled(draft.values.isEmpty)
      }

      LazyVGrid(columns: columns, spacing: 8) {
        ForEach(RegionFilterOption.presets) { region in
          let selected = draft.values.contains(region.code)
          regionCard(region, selected: selected) {
            draft.toggle(region.code)
          }
        }
      }

      if !draft.customCodes.isEmpty {
        InlineFormBlock(L10n.tr("自定义地区码（已无损保留，点击可移除）")) {
          SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(draft.customCodes, id: \.self) { code in
              SubStoreFilterChip(Text(verbatim: code), selected: true) {
                draft.toggle(code)
              }
            }
          }
        }
      }
    }
  }

  private func regionCard(
    _ region: RegionFilterOption,
    selected: Bool,
    action: @escaping () -> Void
  ) -> some View {
    let shape = RoundedRectangle(
      cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
    return Button(action: action) {
      HStack(spacing: 8) {
        Text(verbatim: region.flag)
          .font(.title3)
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: region.name)
            .font(SubStoreTypography.body.weight(selected ? .semibold : .medium))
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          Text(verbatim: region.code)
            .font(SubStoreTypography.tag)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer(minLength: 2)
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
          .font(SubStoreTypography.icon(15, .medium))
          .foregroundStyle(selected ? SubStorePalette.control : SubStorePalette.faint)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        shape.fill(selected ? SubStorePalette.controlTint : SubStorePalette.subtle.opacity(0.6))
          .overlay {
            shape.strokeBorder(
              selected ? SubStorePalette.control.opacity(0.55) : SubStorePalette.lineSubtle,
              lineWidth: selected ? 1 : SubStoreMetrics.Size.hairline
            )
          }
      }
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("区域卡片-\(region.code)")
  }
}

// MARK: - 5. Type Filter

private struct InlineTypeFilterForm: View {
  @Binding var draft: TypeFilterDraft
  @State private var searchText = ""

  private var trimmedQuery: String {
    searchText.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var filteredOptions: [ProxyProtocolOption] {
    guard !trimmedQuery.isEmpty else { return ProxyProtocolOption.all }
    return ProxyProtocolOption.all.filter {
      $0.code.localizedCaseInsensitiveContains(trimmedQuery)
        || $0.displayName.localizedCaseInsensitiveContains(trimmedQuery)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        SubStoreSegmented(
          selection: $draft.keep,
          options: [true, false],
          small: true
        ) { keep in
          Text(keep ? L10n.tr("保留匹配协议") : L10n.tr("移除匹配协议"))
        }
        .frame(width: 240)
        .accessibilityIdentifier("协议过滤模式分段")

        SubStoreSearchField(
          L10n.tr("搜索 %lld 种代理协议", ProxyProtocolOption.all.count),
          text: $searchText,
          desk: true
        )
        .frame(maxWidth: 260)
        .accessibilityIdentifier("协议搜索框")

        Spacer(minLength: 6)

        Text(L10n.tr("已选 %lld/%lld", draft.values.count, ProxyProtocolOption.all.count))
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)

        Button(L10n.tr("常用")) { draft.selectCommon() }
          .buttonStyle(.secondary(.small))
        Button(L10n.tr("全选")) { draft.selectAll() }
          .buttonStyle(.secondary(.small))
        Button(L10n.tr("清空")) { draft.clearKnown() }
          .buttonStyle(.secondary(.small))
          .disabled(draft.values.isEmpty)
      }

      if trimmedQuery.isEmpty {
        InlineFormBlock(L10n.tr("常用主流协议")) {
          protocolChipsGrid(ProxyProtocolOption.common)
        }
        InlineFormBlock(L10n.tr("全部 %lld 种协议", ProxyProtocolOption.all.count)) {
          protocolChipsGrid(ProxyProtocolOption.all)
        }
      } else {
        InlineFormBlock(L10n.tr("搜索结果 · %lld", filteredOptions.count)) {
          if filteredOptions.isEmpty {
            Text(L10n.tr("未找到匹配的协议"))
              .font(SubStoreTypography.facts)
              .foregroundStyle(SubStorePalette.ink3)
          } else {
            protocolChipsGrid(filteredOptions)
          }
        }
      }

      if !draft.customCodes.isEmpty {
        InlineFormBlock(L10n.tr("扩展协议标识（已无损保留，点击可移除）")) {
          SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(draft.customCodes, id: \.self) { code in
              SubStoreFilterChip(Text(verbatim: code), selected: true) {
                draft.toggle(code)
              }
            }
          }
        }
      }
    }
  }

  private func protocolChipsGrid(_ options: [ProxyProtocolOption]) -> some View {
    SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 7) {
      ForEach(options) { option in
        let selected = draft.values.contains(option.code)
        SubStoreFilterChip(
          Text(verbatim: option.displayName),
          selected: selected
        ) {
          draft.toggle(option.code)
        }
        .accessibilityIdentifier("协议芯片-\(option.code)")
      }
    }
  }
}

// MARK: - 6/7/8. Regex Filter / Regex Sort / Regex Delete

private struct InlineRegexFilterForm: View {
  @Binding var draft: RegexFilterDraft

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        SubStoreSegmented(selection: $draft.keep, options: [true, false], small: true) { keep in
          Text(keep ? L10n.tr("保留匹配节点") : L10n.tr("移除匹配节点"))
        }
        .frame(width: 240)
        .accessibilityIdentifier("正则过滤模式分段")
        Spacer(minLength: 0)
      }

      InlineRegexPatternListView(
        title: L10n.tr("正则表达式列表"),
        placeholder: L10n.tr("输入匹配正则，如 (?i)香港|HK"),
        footnote: L10n.tr("已禁用系统智能引号，支持上下调整顺序与行内编辑；红色语法提示仅供参考不阻塞 JS 扩展正则保存。"),
        rules: $draft.rules
      )
    }
  }
}

private struct InlineRegexSortOperatorForm: View {
  @Binding var draft: RegexSortOperatorDraft

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      InlineFormBlock(L10n.tr("匹配后组内排序")) {
        SubStoreSegmented(
          selection: $draft.order,
          options: RegexSortOperatorDraft.Order.allCases,
          small: true
        ) { order in
          Text(verbatim: order.title)
        }
        .frame(maxWidth: 320)
        .accessibilityIdentifier("正则排序方向分段")
      }

      InlineRegexPatternListView(
        title: L10n.tr("优先级正则列表（从上到下优先）"),
        placeholder: L10n.tr("输入优先匹配正则，如 HK|香港"),
        footnote: L10n.tr("节点将按列表中从上到下的正则优先级依次归组排序。"),
        rules: $draft.expressions
      )
    }
  }
}

private struct InlineRegexDeleteOperatorForm: View {
  @Binding var draft: RegexDeleteOperatorDraft

  var body: some View {
    InlineRegexPatternListView(
      title: L10n.tr("要删除的正则表达式"),
      placeholder: L10n.tr("输入要从节点名中删除的正则，如 \\[.*?\\]"),
      footnote: L10n.tr("将依次从节点名称中移除所有命中以下正则表达式的片段。"),
      rules: $draft.expressions
    )
  }
}

private struct InlineRegexPatternListView: View {
  let title: String
  let placeholder: String
  let footnote: String
  @Binding var rules: [RegexPatternRule]

  @State private var draftInput = ""
  @State private var expandedRuleID: UUID?

  private var draftSyntaxError: String? {
    RegexSyntaxChecker.validationMessage(for: draftInput)
  }

  var body: some View {
    InlineFormBlock(title, footnote: footnote) {
      Text(L10n.tr("%lld 条", rules.count))
        .font(SubStoreTypography.tag)
        .monospacedDigit()
        .foregroundStyle(SubStorePalette.ink3)
    } content: {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          RegexSafeTextField(
            placeholder: placeholder,
            text: $draftInput,
            accessibilityIdentifier: "新增正则输入框"
          ) {
            appendDraft()
          }
          .frame(minHeight: 26)
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
          )

          Button {
            appendDraft()
          } label: {
            Label(L10n.tr("添加"), systemImage: "plus")
          }
          .buttonStyle(.primary(.small))
          .disabled(draftInput.isEmpty)
          .accessibilityIdentifier("添加正则规则按钮")
        }

        RegexSnippetBar { snippet in
          draftInput += snippet
        }

        if let draftSyntaxError {
          Label(draftSyntaxError, systemImage: "exclamationmark.triangle")
            .font(SubStoreTypography.pill)
            .foregroundStyle(SubStorePalette.danger)
        }

        if rules.isEmpty {
          Text(L10n.tr("暂无正则规则，请在上方输入后回车或点击「添加」。"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
            .padding(.vertical, 4)
        } else {
          VStack(spacing: 6) {
            ForEach(Array(rules.enumerated()), id: \.element.id) { index, rule in
              ruleRow(rule, index: index)
            }
          }
        }
      }
    }
  }

  private func ruleRow(_ rule: RegexPatternRule, index: Int) -> some View {
    let isEditing = expandedRuleID == rule.id
    return VStack(alignment: .leading, spacing: 6) {
      if isEditing {
        HStack(spacing: 8) {
          RegexSafeTextField(
            placeholder: placeholder,
            text: rulePatternBinding(for: rule.id)
          ) {
            expandedRuleID = nil
          }
          .frame(minHeight: 26)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(
            SubStorePalette.card,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
          )

          Button(L10n.tr("完成")) {
            expandedRuleID = nil
          }
          .buttonStyle(.primary(.small))
        }
      } else {
        HStack(spacing: 8) {
          Text(verbatim: "\(index + 1).")
            .font(SubStoreTypography.tag)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.faint)
            .frame(width: 22, alignment: .trailing)

          Button {
            expandedRuleID = rule.id
          } label: {
            Text(verbatim: rule.pattern.isEmpty ? L10n.tr("(空表达式)") : rule.pattern)
              .font(SubStoreTypography.code)
              .foregroundStyle(
                rule.pattern.isEmpty ? SubStorePalette.faint : SubStorePalette.ink
              )
              .frame(maxWidth: .infinity, alignment: .leading)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)

          if rules.count > 1 {
            Button {
              moveRule(at: index, offset: -1)
            } label: {
              Image(systemName: "arrow.up")
                .font(SubStoreTypography.icon(11, .semibold))
            }
            .buttonStyle(.plain)
            .disabled(index == 0)
            .foregroundStyle(index == 0 ? SubStorePalette.disabled : SubStorePalette.ink3)

            Button {
              moveRule(at: index, offset: 1)
            } label: {
              Image(systemName: "arrow.down")
                .font(SubStoreTypography.icon(11, .semibold))
            }
            .buttonStyle(.plain)
            .disabled(index == rules.count - 1)
            .foregroundStyle(
              index == rules.count - 1 ? SubStorePalette.disabled : SubStorePalette.ink3
            )
          }

          Button {
            expandedRuleID = rule.id
          } label: {
            Image(systemName: "pencil")
              .font(SubStoreTypography.icon(12))
              .foregroundStyle(SubStorePalette.ink3)
          }
          .buttonStyle(.plain)
          .help(L10n.tr("编辑正则"))

          Button {
            rules.removeAll { $0.id == rule.id }
          } label: {
            Image(systemName: "trash")
              .font(SubStoreTypography.icon(12))
              .foregroundStyle(SubStorePalette.danger)
          }
          .buttonStyle(.plain)
          .help(L10n.tr("删除规则"))
        }
      }

      if let error = rule.syntaxError {
        Label(error, systemImage: "exclamationmark.triangle")
          .font(SubStoreTypography.pill)
          .foregroundStyle(SubStorePalette.danger)
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(
      SubStorePalette.subtle.opacity(0.6),
      in: RoundedRectangle(cornerRadius: 8, style: .continuous)
    )
  }

  private func rulePatternBinding(for id: UUID) -> Binding<String> {
    Binding(
      get: { rules.first { $0.id == id }?.pattern ?? "" },
      set: { newValue in
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[index].pattern = newValue
      }
    )
  }

  private func moveRule(at index: Int, offset: Int) {
    let target = index + offset
    guard rules.indices.contains(index), rules.indices.contains(target) else { return }
    rules.swapAt(index, target)
  }

  private func appendDraft() {
    guard !draftInput.isEmpty else { return }
    rules.append(RegexPatternRule(pattern: draftInput))
    draftInput = ""
  }
}

// MARK: - 9. Regex Rename Operator

private struct InlineRegexRenameOperatorForm: View {
  @Binding var draft: RegexRenameOperatorDraft
  @State private var newExpr = ""
  @State private var newNow = ""
  @State private var expandedRuleID: UUID?

  private var newExprError: String? {
    RegexSyntaxChecker.validationMessage(for: newExpr)
  }

  var body: some View {
    InlineFormBlock(
      L10n.tr("重命名规则"),
      footnote: L10n.tr("按从上到下顺序依次执行替换；支持 $1 / $2 捕获组引用，单击任意行可直接编辑。")
    ) {
      Text(L10n.tr("%lld 组", draft.rules.count))
        .font(SubStoreTypography.tag)
        .monospacedDigit()
        .foregroundStyle(SubStorePalette.ink3)
    } content: {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          RegexSafeTextField(
            placeholder: L10n.tr("匹配正则 (expr)，如 Hong\\s*Kong"),
            text: $newExpr,
            accessibilityIdentifier: "新增重命名匹配正则"
          )
          .frame(minHeight: 26)
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
          )

          Image(systemName: "arrow.right")
            .font(SubStoreTypography.icon(11, .semibold))
            .foregroundStyle(SubStorePalette.faint)

          RegexSafeTextField(
            placeholder: L10n.tr("替换为 (now)，支持 $1/$2，留空表示删除"),
            text: $newNow,
            accessibilityIdentifier: "新增重命名替换文本"
          ) {
            appendRule()
          }
          .frame(minHeight: 26)
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .background(
            SubStorePalette.subtle,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
          )

          Button {
            appendRule()
          } label: {
            Label(L10n.tr("添加"), systemImage: "plus")
          }
          .buttonStyle(.primary(.small))
          .disabled(newExpr.isEmpty)
          .accessibilityIdentifier("添加重命名规则按钮")
        }

        RegexSnippetBar { snippet in
          newExpr += snippet
        }

        if let newExprError {
          Label(newExprError, systemImage: "exclamationmark.triangle")
            .font(SubStoreTypography.pill)
            .foregroundStyle(SubStorePalette.danger)
        }

        if draft.rules.isEmpty {
          Text(L10n.tr("暂无重命名规则，请在上方填写匹配正则与替换内容后添加。"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
            .padding(.vertical, 4)
        } else {
          VStack(spacing: 6) {
            ForEach(Array(draft.rules.enumerated()), id: \.element.id) { index, rule in
              renameRuleRow(rule, index: index)
            }
          }
        }
      }
    }
  }

  private func renameRuleRow(_ rule: RegexRenameRule, index: Int) -> some View {
    let isEditing = expandedRuleID == rule.id
    return VStack(alignment: .leading, spacing: 6) {
      if isEditing {
        HStack(spacing: 8) {
          RegexSafeTextField(
            placeholder: L10n.tr("匹配正则 (expr)"),
            text: ruleExprBinding(for: rule.id)
          )
          .frame(minHeight: 26)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(
            SubStorePalette.card,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
          )

          Image(systemName: "arrow.right")
            .font(SubStoreTypography.icon(11, .semibold))
            .foregroundStyle(SubStorePalette.control)

          RegexSafeTextField(
            placeholder: L10n.tr("替换为 (now)"),
            text: ruleNowBinding(for: rule.id)
          ) {
            expandedRuleID = nil
          }
          .frame(minHeight: 26)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(
            SubStorePalette.card,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
          )

          Button(L10n.tr("完成")) {
            expandedRuleID = nil
          }
          .buttonStyle(.primary(.small))
        }
      } else {
        HStack(spacing: 8) {
          Text(verbatim: "\(index + 1).")
            .font(SubStoreTypography.tag)
            .monospacedDigit()
            .foregroundStyle(SubStorePalette.faint)
            .frame(width: 22, alignment: .trailing)

          Button {
            expandedRuleID = rule.id
          } label: {
            HStack(spacing: 8) {
              Text(verbatim: rule.expr.isEmpty ? L10n.tr("(空正则)") : rule.expr)
                .font(SubStoreTypography.code)
                .foregroundStyle(SubStorePalette.ink)
              Image(systemName: "arrow.right")
                .font(SubStoreTypography.icon(11, .semibold))
                .foregroundStyle(SubStorePalette.control)
              Text(verbatim: rule.now.isEmpty ? L10n.tr("(替换为空)") : rule.now)
                .font(SubStoreTypography.code)
                .foregroundStyle(rule.now.isEmpty ? SubStorePalette.faint : SubStorePalette.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)

          if draft.rules.count > 1 {
            Button {
              moveRule(at: index, offset: -1)
            } label: {
              Image(systemName: "arrow.up")
                .font(SubStoreTypography.icon(11, .semibold))
            }
            .buttonStyle(.plain)
            .disabled(index == 0)
            .foregroundStyle(index == 0 ? SubStorePalette.disabled : SubStorePalette.ink3)

            Button {
              moveRule(at: index, offset: 1)
            } label: {
              Image(systemName: "arrow.down")
                .font(SubStoreTypography.icon(11, .semibold))
            }
            .buttonStyle(.plain)
            .disabled(index == draft.rules.count - 1)
            .foregroundStyle(
              index == draft.rules.count - 1 ? SubStorePalette.disabled : SubStorePalette.ink3
            )
          }

          Button {
            expandedRuleID = rule.id
          } label: {
            Image(systemName: "pencil")
              .font(SubStoreTypography.icon(12))
              .foregroundStyle(SubStorePalette.ink3)
          }
          .buttonStyle(.plain)

          Button {
            draft.rules.removeAll { $0.id == rule.id }
          } label: {
            Image(systemName: "trash")
              .font(SubStoreTypography.icon(12))
              .foregroundStyle(SubStorePalette.danger)
          }
          .buttonStyle(.plain)
        }
      }

      if let error = rule.syntaxError {
        Label(error, systemImage: "exclamationmark.triangle")
          .font(SubStoreTypography.pill)
          .foregroundStyle(SubStorePalette.danger)
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(
      SubStorePalette.subtle.opacity(0.6),
      in: RoundedRectangle(cornerRadius: 8, style: .continuous)
    )
  }

  private func ruleExprBinding(for id: UUID) -> Binding<String> {
    Binding(
      get: { draft.rules.first { $0.id == id }?.expr ?? "" },
      set: { newValue in
        guard let index = draft.rules.firstIndex(where: { $0.id == id }) else { return }
        draft.rules[index].expr = newValue
      }
    )
  }

  private func ruleNowBinding(for id: UUID) -> Binding<String> {
    Binding(
      get: { draft.rules.first { $0.id == id }?.now ?? "" },
      set: { newValue in
        guard let index = draft.rules.firstIndex(where: { $0.id == id }) else { return }
        draft.rules[index].now = newValue
      }
    )
  }

  private func moveRule(at index: Int, offset: Int) {
    let target = index + offset
    guard draft.rules.indices.contains(index), draft.rules.indices.contains(target) else { return }
    draft.rules.swapAt(index, target)
  }

  private func appendRule() {
    guard !newExpr.isEmpty else { return }
    draft.rules.append(RegexRenameRule(expr: newExpr, now: newNow))
    newExpr = ""
    newNow = ""
  }
}

// MARK: - 10. Handle Duplicate Operator

private struct InlineHandleDuplicateOperatorForm: View {
  @Binding var draft: HandleDuplicateOperatorDraft
  @State private var customFieldInput = ""

  private var previewSamples: [String] {
    draft.previewRenamedSamples(baseName: L10n.tr("香港"), count: 3)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      InlineFormBlock(
        L10n.tr("去重依据字段"),
        footnote: L10n.tr("按所选字段组合判定节点是否重复；默认按 name（节点名称）去重。")
      ) {
        Text(L10n.tr("已选 %lld 项", draft.fields.count))
          .font(SubStoreTypography.tag)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
      } content: {
        VStack(alignment: .leading, spacing: 8) {
          SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 7) {
            ForEach(HandleDuplicateOperatorDraft.presetFields, id: \.self) { field in
              let selected = draft.fields.contains(field)
              SubStoreFilterChip(Text(verbatim: field), selected: selected) {
                toggleField(field)
              }
              .accessibilityIdentifier("去重字段芯片-\(field)")
            }
          }

          HStack(spacing: 8) {
            TextField(L10n.tr("添加自定义字段名，如 cipher"), text: $customFieldInput)
              .textFieldStyle(.roundedBorder)
              .font(SubStoreTypography.code)
              .autocorrectionDisabled()
              .frame(maxWidth: 260)
              .onSubmit { appendCustomField() }

            Button(L10n.tr("添加字段")) {
              appendCustomField()
            }
            .buttonStyle(.secondary(.small))
            .disabled(customFieldInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
      }

      Divider().overlay(SubStorePalette.lineSubtle)

      HStack(spacing: 16) {
        InlineFormBlock(L10n.tr("重复处理方式")) {
          SubStoreSegmented(
            selection: $draft.action,
            options: HandleDuplicateOperatorDraft.Action.allCases,
            small: true
          ) { action in
            Text(verbatim: action.title)
          }
          .frame(width: 240)
          .accessibilityIdentifier("去重处理方式分段")
        }

        if draft.action == .rename {
          InlineFormBlock(L10n.tr("序号位置")) {
            SubStoreSegmented(
              selection: $draft.position,
              options: HandleDuplicateOperatorDraft.Position.allCases,
              small: true
            ) { position in
              Text(verbatim: position.title)
            }
            .frame(width: 220)
            .accessibilityIdentifier("去重序号位置分段")
          }
        }

        Spacer(minLength: 0)
      }

      if draft.action == .rename {
        HStack(spacing: 8) {
          Image(systemName: "sparkles")
            .font(SubStoreTypography.icon(13, .semibold))
            .foregroundStyle(SubStorePalette.control)
          Text(L10n.tr("实时效果"))
            .font(SubStoreTypography.facts.weight(.semibold))
            .foregroundStyle(SubStorePalette.ink2)
          Text(L10n.tr("香港"))
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink3)
          Image(systemName: "arrow.right")
            .font(SubStoreTypography.icon(11, .semibold))
            .foregroundStyle(SubStorePalette.faint)
          Text(verbatim: previewSamples.joined(separator: "  ·  "))
            .font(SubStoreTypography.code)
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
          SubStorePalette.controlTint,
          in: RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.regularTile, style: .continuous)
        )
        .accessibilityIdentifier("去重实时预览卡")

        HStack(alignment: .top, spacing: 16) {
          InlineFormBlock(L10n.tr("连接符")) {
            VStack(alignment: .leading, spacing: 6) {
              TextField(L10n.tr("如 - 或空格"), text: $draft.link)
                .textFieldStyle(.roundedBorder)
                .font(SubStoreTypography.code)
                .autocorrectionDisabled()
                .frame(width: 140)
                .accessibilityIdentifier("去重连接符输入")

              SubStoreFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                ForEach(
                  [
                    ("-", L10n.tr("连字符 -")),
                    (" ", L10n.tr("空格")),
                    ("_", L10n.tr("下划线 _")),
                    ("", L10n.tr("无连接符")),
                  ],
                  id: \.0
                ) { value, label in
                  SubStoreFilterChip(Text(verbatim: label), selected: draft.link == value) {
                    draft.link = value
                  }
                }
              }
            }
          }
          .frame(maxWidth: 280)

          InlineFormBlock(L10n.tr("编号字符模板（空格分隔）")) {
            VStack(alignment: .leading, spacing: 6) {
              TextField("0 1 2 3 4 5 6 7 8 9", text: $draft.template)
                .textFieldStyle(.roundedBorder)
                .font(SubStoreTypography.code)
                .autocorrectionDisabled()
                .accessibilityIdentifier("去重模板输入")

              SubStoreFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                ForEach(HandleDuplicateOperatorDraft.TemplatePreset.all) { preset in
                  SubStoreFilterChip(
                    Text(verbatim: preset.title),
                    selected: draft.template == preset.value
                  ) {
                    draft.template = preset.value
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  private func toggleField(_ field: String) {
    if let idx = draft.fields.firstIndex(of: field) {
      if draft.fields.count > 1 {
        draft.fields.remove(at: idx)
      }
    } else {
      draft.fields.append(field)
    }
  }

  private func appendCustomField() {
    let trimmed = customFieldInput.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    if !draft.fields.contains(trimmed) {
      draft.fields.append(trimmed)
    }
    customFieldInput = ""
  }
}

// MARK: - 11. Add Proxies From Subscription Operator

private struct InlineAddProxiesFromSubscriptionForm: View {
  @Environment(AppState.self) private var appState
  @Environment(ResourceSyncBus.self) private var syncBus

  @Binding var draft: AddProxiesFromSubscriptionDraft

  @State private var cachedNameByType: [AddProxiesFromSubscriptionDraft.SourceType: String] = [:]
  @State private var showsSourcePicker = false
  @State private var subscriptions: [Subscription] = []
  @State private var collections: [Collection] = []

  private var sourceGroups: [ResourceSourceGroup] {
    [
      ResourceSourceGroup(
        id: AddProxiesFromSubscriptionDraft.SourceType.subscription.rawValue,
        title: L10n.tr("单条订阅"),
        systemImage: "link",
        items: subscriptions.map {
          ResourceSourceItem(
            id: $0.name,
            title: $0.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? $0.name
          )
        }
      ),
      ResourceSourceGroup(
        id: AddProxiesFromSubscriptionDraft.SourceType.collection.rawValue,
        title: L10n.tr("组合订阅"),
        systemImage: "square.stack.3d.up",
        items: collections.map {
          ResourceSourceItem(
            id: $0.name,
            title: $0.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? $0.name
          )
        }
      ),
    ]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      InlineFormBlock(
        L10n.tr("节点来源"),
        footnote: L10n.tr("切换单条订阅与组合订阅时会自动暂存各自已选名称，切回不会丢失。")
      ) {
        HStack(spacing: 10) {
          SubStoreSegmented(
            selection: Binding(
              get: { draft.sourceType },
              set: { switchSourceType(to: $0) }
            ),
            options: AddProxiesFromSubscriptionDraft.SourceType.allCases,
            small: true
          ) { sourceType in
            Text(verbatim: sourceType.title)
          }
          .frame(width: 220)
          .accessibilityIdentifier("合并节点来源类型分段")

          TextField(L10n.tr("输入或选择%@名称", draft.sourceType.title), text: $draft.sourceName)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .accessibilityIdentifier("合并节点来源名称输入")

          Button {
            showsSourcePicker = true
          } label: {
            Label(L10n.tr("选择来源…"), systemImage: "list.bullet")
          }
          .buttonStyle(.secondary(.small))
          .accessibilityIdentifier("打开订阅来源选择器")
        }
      }

      Divider().overlay(SubStorePalette.lineSubtle)

      InlineFormBlock(L10n.tr("写入策略")) {
        HStack(spacing: 16) {
          SubStoreSegmented(
            selection: $draft.position,
            options: AddProxiesFromSubscriptionDraft.Position.allCases,
            small: true
          ) { position in
            Text(verbatim: position.title)
          }
          .frame(width: 280)
          .accessibilityIdentifier("合并节点插入位置分段")

          Toggle(L10n.tr("包含客户端不支持的协议"), isOn: $draft.includeUnsupportedProxy)
            .toggleStyle(.soft)
            .accessibilityIdentifier("包含未支持协议开关")

          Spacer(minLength: 0)
        }
      }
    }
    .onAppear {
      cachedNameByType[draft.sourceType] = draft.sourceName
    }
    .onChange(of: draft.sourceName) { _, newValue in
      cachedNameByType[draft.sourceType] = newValue
    }
    .task(id: "\(appState.connectionContextID)-\(syncBus.subscriptionsRevision)") {
      await loadSources()
    }
    .sheet(isPresented: $showsSourcePicker) {
      ResourceSourcePickerSheet(
        title: L10n.tr("选择节点来源"),
        groups: sourceGroups,
        selection: ResourceSourceSelection(
          groupID: draft.sourceType.rawValue,
          itemID: draft.sourceName
        )
      ) { chosen in
        if let newType = AddProxiesFromSubscriptionDraft.SourceType(rawValue: chosen.groupID) {
          draft.sourceType = newType
        }
        draft.sourceName = chosen.itemID
        cachedNameByType[draft.sourceType] = chosen.itemID
      }
    }
  }

  private func switchSourceType(to next: AddProxiesFromSubscriptionDraft.SourceType) {
    guard next != draft.sourceType else { return }
    cachedNameByType[draft.sourceType] = draft.sourceName
    draft.sourceType = next
    draft.sourceName = cachedNameByType[next] ?? ""
  }

  private func loadSources() async {
    guard let baseURL = appState.currentProfile?.baseURL else { return }
    let subService = SubscriptionService(client: appState.apiClient)
    let colService = CollectionService(client: appState.apiClient)
    async let subs = try? subService.list(baseURL: baseURL)
    async let cols = try? colService.list(baseURL: baseURL)
    subscriptions = await subs ?? []
    collections = await cols ?? []
  }
}
