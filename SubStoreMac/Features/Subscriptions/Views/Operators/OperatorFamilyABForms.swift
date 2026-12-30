import SwiftUI

// MARK: - 1. Flag Operator 表单

struct FlagOperatorForm: View {
  @Binding var draft: FlagOperatorDraft

  var body: some View {
    Section {
      SubStoreSegmented(
        selection: $draft.mode,
        options: FlagOperatorDraft.Mode.allCases
      ) { mode in
        Text(verbatim: mode.title)
      }
      .formBareRow()
      .accessibilityIdentifier("旗帜操作模式分段")
    } header: {
      Text(L10n.tr("操作模式"))
    } footer: {
      FormFootnoteMark {
        Text(L10n.tr("自动识别节点名称中的国家或地区关键词，并统一添加或移除 Emoji 国旗前缀。"))
      }
    }

    if draft.mode == .add {
      Section {
        SubStoreSegmented(
          selection: $draft.tw,
          options: FlagOperatorDraft.TaiwanFlag.allCases
        ) { option in
          Text(verbatim: option.title)
        }
        .formBareRow()
        .accessibilityIdentifier("台湾旗帜替换分段")
      } header: {
        Text(L10n.tr("识别为台湾地区时显示为"))
      } footer: {
        FormFootnoteMark {
          Text(L10n.tr("免责声明：本选项仅用于调整 Emoji 旗帜以便在不同客户端正确展示，不包含任何政治意味。"))
        }
      }
    }
  }
}

// MARK: - 2. Sort Operator 表单

struct SortOperatorForm: View {
  @Binding var draft: SortOperatorDraft

  var body: some View {
    Section {
      ForEach(SortOperatorDraft.Order.allCases) { order in
        FormRadioRow(
          title: Text(verbatim: order.title),
          note: Text(verbatim: order.subtitle),
          selected: draft.order == order
        ) {
          draft.order = order
        }
        .accessibilityIdentifier("节点排序选项-\(order.rawValue)")
      }
    } header: {
      Text(L10n.tr("排序方式"))
    } footer: {
      FormFootnoteMark {
        Text(L10n.tr("对当前管线中的全部节点重新排序；如需按特定地区优先排序，请使用「正则排序」。"))
      }
    }
  }
}

// MARK: - 3. Resolve Domain Operator 表单

struct ResolveDomainOperatorForm: View {
  @Binding var draft: ResolveDomainOperatorDraft

  var body: some View {
    if draft.hasIPAPIIPv6Conflict {
      Section {
        SubStoreBanner(tone: .warn, systemImage: "exclamationmark.triangle.fill") {
          Text(L10n.tr("IP-API 不支持 IPv6 解析，请更换其他 DNS 提供商或切换解析类型为 IPv4。"))
        }
        .formBareRow()
        .accessibilityIdentifier("域名解析IPAPI警告")
      }
    }

    Section {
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
      .padding(.vertical, 4)

      if draft.provider == .custom {
        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.tr("自定义 DNS 地址（支持 DoH / DoT / TCP / UDP，每行一条）"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
          TextField(
            text: $draft.url,
            prompt: Text("https://1.1.1.1/dns-query\nhttps://223.5.5.5/dns-query")
              .foregroundStyle(SubStorePalette.ink3),
            axis: .vertical
          ) {
            Text(L10n.tr("自定义 DNS 地址"))
          }
          .font(SubStoreTypography.code)
          .lineLimit(2...6)
          .autocorrectionDisabled()
          .accessibilityIdentifier("自定义DNS地址")
        }
        .padding(.vertical, 4)

        Toggle(
          L10n.tr("跳过 TLS 证书验证"),
          isOn: Binding(
            get: { draft.tlsSkipCertVerify == .enabled },
            set: { draft.tlsSkipCertVerify = $0 ? .enabled : .disabled }
          )
        )
        .toggleStyle(.soft)
        .accessibilityIdentifier("域名解析跳过TLS验证")

        LabeledContent(L10n.tr("DNS 并发数")) {
          TextField(
            text: $draft.dnsConcurrency,
            prompt: Text(L10n.tr("默认")).foregroundStyle(SubStorePalette.ink3)
          ) {
            Text(L10n.tr("DNS 并发数"))
          }
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: 140)
          .accessibilityIdentifier("域名解析DNS并发")
        }
      }
    } header: {
      Text(L10n.tr("DNS 提供商"))
    }

    Section {
      SubStoreSegmented(
        selection: $draft.type,
        options: ResolveDomainOperatorDraft.RecordType.allCases
      ) { recordType in
        Text(verbatim: recordType.title)
      }
      .padding(.vertical, 2)
      .accessibilityIdentifier("域名解析类型分段")

      SubStoreMenuSelectRow(
        L10n.tr("过滤结果"),
        selection: $draft.filter,
        options: ResolveDomainOperatorDraft.FilterMode.allCases,
        optionLabel: \.title
      )
      .accessibilityIdentifier("域名解析过滤策略")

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
        LabeledContent(L10n.tr("缓存有效期 (cacheTtl)")) {
          TextField(
            text: $draft.cacheTtl,
            prompt: Text(L10n.tr("默认")).foregroundStyle(SubStorePalette.ink3)
          ) {
            Text(L10n.tr("缓存有效期"))
          }
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: 140)
          .accessibilityIdentifier("域名解析缓存TTL")
        }
      }
    } header: {
      Text(L10n.tr("解析与缓存策略"))
    } footer: {
      FormFootnoteMark {
        Text(L10n.tr("选择 IPv6 解析时会自动兼容转换 NATMap 的 IP4P 地址记录。"))
      }
    }

    Section {
      LabeledContent(L10n.tr("EDNS 客户端 IP")) {
        TextField(
          text: $draft.edns,
          prompt: Text(L10n.tr("如 223.6.6.6")).foregroundStyle(SubStorePalette.ink3)
        ) {
          Text(L10n.tr("EDNS 客户端 IP"))
        }
        .font(SubStoreTypography.code)
        .multilineTextAlignment(.trailing)
        .autocorrectionDisabled()
        .frame(maxWidth: 180)
        .accessibilityIdentifier("域名解析EDNS")
      }

      LabeledContent(L10n.tr("节点并发数")) {
        TextField(
          text: $draft.concurrency,
          prompt: Text(L10n.tr("默认")).foregroundStyle(SubStorePalette.ink3)
        ) {
          Text(L10n.tr("节点并发数"))
        }
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: 140)
      }

      LabeledContent(L10n.tr("超时时间 (ms)")) {
        TextField(
          text: $draft.timeout,
          prompt: Text(L10n.tr("默认")).foregroundStyle(SubStorePalette.ink3)
        ) {
          Text(L10n.tr("超时时间"))
        }
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: 140)
      }
    } header: {
      Text(L10n.tr("高级网络参数（可选）"))
    } footer: {
      FormFootnoteMark {
        Text(L10n.tr("留空的数值字段在保存时会自动省略，交由后端采用默认策略。"))
      }
    }
  }
}

// MARK: - 4. Region Filter 表单（8 地区 2 列网格卡片）

struct RegionFilterForm: View {
  @Binding var draft: RegionFilterDraft

  private let columns = [
    GridItem(.flexible(), spacing: 10),
    GridItem(.flexible(), spacing: 10),
  ]

  var body: some View {
    Section {
      SubStoreSegmented(
        selection: $draft.keep,
        options: [true, false]
      ) { keep in
        Text(keep ? L10n.tr("保留匹配节点") : L10n.tr("移除匹配节点"))
      }
      .formBareRow()
      .accessibilityIdentifier("区域过滤模式分段")
    } header: {
      Text(L10n.tr("过滤方式"))
    }

    Section {
      HStack(spacing: 8) {
        Text(L10n.tr("已选 %lld 项", draft.values.count))
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Button(L10n.tr("全选")) {
          draft.selectAllPresets()
        }
        .buttonStyle(.secondary(.small))

        Button(L10n.tr("反选")) {
          draft.invertPresets()
        }
        .buttonStyle(.secondary(.small))

        Button(L10n.tr("清空")) {
          draft.clearPresets()
        }
        .buttonStyle(.secondary(.small))
        .disabled(draft.values.isEmpty)
      }
      .formBareRow(bottom: 10)

      LazyVGrid(columns: columns, spacing: 10) {
        ForEach(RegionFilterOption.presets) { region in
          let selected = draft.values.contains(region.code)
          regionCard(region, selected: selected) {
            draft.toggle(region.code)
          }
        }
      }
      .formBareRow()
    } header: {
      Text(L10n.tr("选择国家或地区"))
    }

    if !draft.customCodes.isEmpty {
      Section {
        SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
          ForEach(draft.customCodes, id: \.self) { code in
            SubStoreFilterChip(Text(verbatim: code), selected: true) {
              draft.toggle(code)
            }
          }
        }
        .padding(.vertical, 4)
      } header: {
        Text(L10n.tr("自定义地区码（已无损保留）"))
      } footer: {
        FormFootnoteMark {
          Text(L10n.tr("点击上方标签可移除该自定义地区码。"))
        }
      }
    }
  }

  private func regionCard(
    _ region: RegionFilterOption,
    selected: Bool,
    action: @escaping () -> Void
  ) -> some View {
    let shape = RoundedRectangle(cornerRadius: SubStoreMetrics.Radius.option, style: .continuous)
    return Button(action: action) {
      HStack(spacing: 10) {
        Text(verbatim: region.flag)
          .font(.title3)
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: region.name)
            .font(SubStoreTypography.body.weight(.medium))
            .foregroundStyle(SubStorePalette.ink)
            .lineLimit(1)
          Text(verbatim: region.code)
            .font(SubStoreTypography.pill)
            .foregroundStyle(SubStorePalette.ink3)
        }
        Spacer(minLength: 4)
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
          .font(SubStoreTypography.icon(17, .medium))
          .foregroundStyle(selected ? SubStorePalette.control : SubStorePalette.faint)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        if selected {
          shape.fill(SubStorePalette.controlTint)
            .overlay {
              shape.strokeBorder(SubStorePalette.control, lineWidth: 1.2)
            }
        } else {
          Color.clear.raised(.card, in: shape)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("区域卡片-\(region.code)")
  }
}

// MARK: - 5. Type Filter 表单（31 种协议 + 搜索 + 常用/全部快速勾选）

struct TypeFilterForm: View {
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
    Section {
      SubStoreSegmented(
        selection: $draft.keep,
        options: [true, false]
      ) { keep in
        Text(keep ? L10n.tr("保留匹配协议") : L10n.tr("移除匹配协议"))
      }
      .formBareRow()
      .accessibilityIdentifier("协议过滤模式分段")
    } header: {
      Text(L10n.tr("过滤方式"))
    }

    Section {
      SubStoreSearchField(
        L10n.tr("搜索 %lld 种代理协议", ProxyProtocolOption.all.count),
        text: $searchText,
        desk: true
      )
      .formBareRow(bottom: 12)
      .accessibilityIdentifier("协议搜索框")

      HStack(spacing: 8) {
        Text(L10n.tr("已选 %lld / %lld", draft.values.count, ProxyProtocolOption.all.count))
          .font(SubStoreTypography.facts)
          .monospacedDigit()
          .foregroundStyle(SubStorePalette.ink3)
        Spacer()
        Button(L10n.tr("常用协议")) {
          draft.selectCommon()
        }
        .buttonStyle(.secondary(.small))

        Button(L10n.tr("全选")) {
          draft.selectAll()
        }
        .buttonStyle(.secondary(.small))

        Button(L10n.tr("清空")) {
          draft.clearKnown()
        }
        .buttonStyle(.secondary(.small))
        .disabled(draft.values.isEmpty)
      }
      .formBareRow()
    }

    if trimmedQuery.isEmpty {
      Section {
        protocolChipsGrid(ProxyProtocolOption.common)
      } header: {
        Text(L10n.tr("常用主流协议"))
      }

      Section {
        protocolChipsGrid(ProxyProtocolOption.all)
      } header: {
        Text(L10n.tr("全部 %lld 种协议", ProxyProtocolOption.all.count))
      }
    } else {
      Section {
        if filteredOptions.isEmpty {
          Text(L10n.tr("未找到匹配的协议"))
            .font(SubStoreTypography.facts)
            .foregroundStyle(SubStorePalette.ink3)
            .padding(.vertical, 6)
        } else {
          protocolChipsGrid(filteredOptions)
        }
      } header: {
        Text(L10n.tr("搜索结果 · %lld", filteredOptions.count))
      }
    }

    if !draft.customCodes.isEmpty {
      Section {
        SubStoreFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
          ForEach(draft.customCodes, id: \.self) { code in
            SubStoreFilterChip(Text(verbatim: code), selected: true) {
              draft.toggle(code)
            }
          }
        }
        .padding(.vertical, 4)
      } header: {
        Text(L10n.tr("扩展协议标识（已无损保留）"))
      }
    }
  }

  private func protocolChipsGrid(_ options: [ProxyProtocolOption]) -> some View {
    SubStoreFlowLayout(horizontalSpacing: 7, verticalSpacing: 8) {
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
    .padding(.vertical, 4)
  }
}
