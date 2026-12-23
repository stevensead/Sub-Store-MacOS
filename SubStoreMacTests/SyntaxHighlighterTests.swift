import Foundation
import Testing

@testable import SubStoreMac

struct SyntaxHighlighterTests {
  @Test
  func 自动语言检测覆盖JSON与YAML与JS与TS与纯文本() {
    #expect(SubStoreCodeLanguage.detect(content: "", filenameHint: "clash.yaml") == .yaml)
    #expect(SubStoreCodeLanguage.detect(content: "", filenameHint: "config.json5") == .json)
    #expect(
      SubStoreCodeLanguage.detect(content: "", filenameHint: "WddzzzShadowrocket.conf") == .ini
    )
    #expect(SubStoreCodeLanguage.detect(content: "", filenameHint: "surge.ini") == .ini)
    #expect(SubStoreCodeLanguage.detect(content: "", filenameHint: "script.ts") == .typescript)
    #expect(SubStoreCodeLanguage.detect(content: "", filenameHint: "op.js") == .javascript)

    let conf = """
      # Shadowrocket config
      [General]
      bypass-system = true
      dns-server = 223.5.5.5, 119.29.29.29
      [Rule]
      DOMAIN-SUFFIX,apple.com,DIRECT
      FINAL,PROXY
      """
    #expect(SubStoreCodeLanguage.detect(content: conf) == .ini)

    let json = #"{"name": "hk", "port": 443, "udp": true}"#
    #expect(SubStoreCodeLanguage.detect(content: json) == .json)

    let yaml = """
      proxies:
        - name: 香港 01
          type: vless
          port: 443
      """
    #expect(SubStoreCodeLanguage.detect(content: yaml) == .yaml)

    let js = """
      async function operator(proxies) {
        return proxies.filter(p => p.type === 'vless')
      }
      """
    #expect(SubStoreCodeLanguage.detect(content: js) == .javascript)

    let ts = """
      interface ProxyNode { name: string; port: number }
      const node: ProxyNode = { name: 'HK', port: 443 }
      """
    #expect(SubStoreCodeLanguage.detect(content: ts) == .typescript)

    #expect(
      SubStoreCodeLanguage.detect(content: "ss://YWVzLTI1Ni1nY206cGFzcw@1.1.1.1:443#HK")
        == .plainText)
  }

  @Test
  func 四种语言词法高亮识别关键Token() {
    // JSON / JSON5
    let jsonSpans = SubStoreSyntaxHighlighter.tokenize(
      "// comment\n{\"name\": \"HK\", \"port\": 443, \"udp\": true}",
      language: .json
    )
    #expect(jsonSpans.contains { $0.token == .comment })
    #expect(jsonSpans.contains { $0.token == .tag })
    #expect(jsonSpans.contains { $0.token == .string })
    #expect(jsonSpans.contains { $0.token == .constant })

    // YAML
    let yamlSpans = SubStoreSyntaxHighlighter.tokenize(
      """
      # mihomo config
      proxies:
        - name: "香港"
          port: 443
          udp: true
      """,
      language: .yaml
    )
    #expect(yamlSpans.contains { $0.token == .comment })
    #expect(yamlSpans.contains { $0.token == .tag })
    #expect(yamlSpans.contains { $0.token == .string })
    #expect(yamlSpans.contains { $0.token == .constant })

    // JavaScript
    let jsSpans = SubStoreSyntaxHighlighter.tokenize(
      "async function operator(proxies) { return $content.trim() + 1 }",
      language: .javascript
    )
    #expect(jsSpans.contains { $0.token == .keyword })
    #expect(jsSpans.contains { $0.token == .function })
    #expect(jsSpans.contains { $0.token == .constant })

    // TypeScript
    let tsSpans = SubStoreSyntaxHighlighter.tokenize(
      "interface Node { readonly name: string }",
      language: .typescript
    )
    #expect(tsSpans.contains { $0.token == .keyword })

    // Conf / INI
    let iniSpans = SubStoreSyntaxHighlighter.tokenize(
      """
      # Shadowrocket 配置
      [General]
      bypass-system = true
      dns-server = 223.5.5.5
      [Rule]
      DOMAIN-SUFFIX,apple.com,DIRECT
      """,
      language: .ini
    )
    #expect(iniSpans.contains { $0.token == .comment })
    #expect(iniSpans.contains { $0.token == .keyword })
    #expect(iniSpans.contains { $0.token == .tag })
    #expect(iniSpans.contains { $0.token == .constant })
    #expect(iniSpans.contains { $0.token == .type })
    #expect(iniSpans.contains { $0.token == .string })
  }

  @Test
  func json格式化校验与报错定位正确() throws {
    let raw = #"{"b":1,"a":"https://example.com/path","arr":[true,null]}"#
    let result = try SubStoreCodeFormatter.format(raw, language: .json)
    #expect(result.didChange == true)
    #expect(result.formatted.contains("  \"a\": \"https://example.com/path\""))
    #expect(!result.formatted.contains(#"\/"#))

    let badJSON = "{\n  \"a\": 1,\n  \"b\": \n}"
    let validation = SubStoreCodeFormatter.validate(badJSON, language: .json)
    #expect(validation.isValid == false)
    let expectedPrefix =
      if let line = validation.line {
        L10n.tr("JSON 语法错误（第 %lld 行）：%@", line, "")
      } else {
        L10n.tr("JSON 语法错误：%@", "")
      }
    #expect(validation.message.hasPrefix(expectedPrefix))

    #expect(throws: CodeFormatError.self) {
      _ = try SubStoreCodeFormatter.format(badJSON, language: .json)
    }
  }

  @Test
  func yaml与JS基础语法校验能识别常见错误() throws {
    let tabYAML = "proxies:\n\t- name: HK   \n"
    let tabCheck = SubStoreCodeFormatter.validate(tabYAML, language: .yaml)
    #expect(tabCheck.isValid == false)
    #expect(tabCheck.line == 2)

    let formattedYAML = try SubStoreCodeFormatter.format(tabYAML, language: .yaml)
    #expect(formattedYAML.formatted == "proxies:\n  - name: HK\n")
    #expect(
      SubStoreCodeFormatter.validate(formattedYAML.formatted, language: .yaml).isValid == true)

    let unclosedQuoteYAML = "name: \"unclosed"
    #expect(SubStoreCodeFormatter.validate(unclosedQuoteYAML, language: .yaml).isValid == false)

    let badJS = "function test() {\n  const x = [1, 2\n}"
    let jsCheck = SubStoreCodeFormatter.validate(badJS, language: .javascript)
    #expect(jsCheck.isValid == false)
    #expect(jsCheck.line == 3)

    let goodJS = "function test() {\n  return { ok: true }\n}"
    #expect(SubStoreCodeFormatter.validate(goodJS, language: .javascript).isValid == true)
  }

  @Test
  func 大文件保护阈值正确触发() {
    let small = String(repeating: "a: 1\n", count: 100)
    #expect(SubStoreSyntaxHighlighter.requiresLargeFileProtection(small) == false)

    let tooManyLines = String(repeating: "x\n", count: 4_050)
    #expect(SubStoreSyntaxHighlighter.requiresLargeFileProtection(tooManyLines) == true)

    let tooManyBytes = String(repeating: "a", count: 155 * 1024)
    #expect(SubStoreSyntaxHighlighter.requiresLargeFileProtection(tooManyBytes) == true)
  }
}
