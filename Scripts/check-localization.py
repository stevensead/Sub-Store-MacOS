#!/usr/bin/env python3
"""
Sub-Store for macOS 国际化防漏与质量校验脚本。

校验内容：
1. 俄语残留清零：Localizable.xcstrings、project.pbxproj (knownRegions) 及 SubStoreMac 源码均无俄语残留；
2. Localizable.xcstrings 完整性：仅含 zh-Hans / en 语种，所有 key 均具备非空双语译文，格式占位符完全匹配，英文译文无意外中文残留；
3. 源码 L10n.tr(...) 双向校验：所有 L10n.tr / AppLocalization.tr 调用 key 均存在于 Localizable.xcstrings，无 Swift 插值误用；
4. 源码硬编码中文防漏扫描：除注释、accessibilityIdentifier、语言自名、双语搜索词及极少数内部技术常量外，用户可见裸中文必须为 0。
"""

from __future__ import annotations

import glob
import json
import os
import re
import sys
from collections import Counter

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(SCRIPT_DIR)
SRC_ROOT = os.path.join(REPO_ROOT, "SubStoreMac")
XCSTRINGS_PATH = os.path.join(SRC_ROOT, "Resources", "Localizable.xcstrings")
PBXPROJ_PATH = os.path.join(REPO_ROOT, "SubStoreMac.xcodeproj", "project.pbxproj")

CJK_RE = re.compile(r"[\u4e00-\u9fff]")
# 匹配 printf/Foundation 格式说明符（忽略转义 %%）
FORMAT_SPEC_RE = re.compile(
    r"%(?:%|(?P<pos>\d+\$)?(?P<flags>[-+ 0#]*)(?P<width>\*|\d+)?(?P<prec>\.(?:\*|\d+))?(?P<len>hh|h|ll|l|q|L|z|t|j)?(?P<type>[@dDuUxXoOeEfFgGcCsSpPaA]))"
)

# 精确白名单：极少数非用户可见或属于协议/技术契约的内部中文字符串
TECH_STRING_ALLOWLIST: dict[str, set[str]] = {
    "App/SidebarCloudSyncCard.swift": {
        "上传",
        "下载",
        "yyyy年M月d日 HH:mm:ss",
    },
    "Core/DesignSystem/Code/SubStoreCodeEditorView.swift": {
        "代码编辑器必须使用纯正 TextKit 1 管线",
        "layoutManager 绑定不一致",
        "textStorage 绑定不一致",
        "textContainer 绑定不一致",
    },
    "Core/Networking/APIClient.swift": {
        "开始请求 \\(endpoint.method.rawValue, privacy: .public) \\(baseURL.host ?? \"unknown\", privacy: .private)",
    },
    "Core/Networking/JSONValue.swift": {
        "无法解码动态 JSON 值",
    },
    "Domain/Models/Artifact.swift": {
        r"成功\s*(\d+)\s*个[，,\s]+失败\s*(\d+)\s*个",
    },
    "Features/Subscriptions/Models/OperatorArgumentsContracts.swift": {
        "零 一 二 三 四 五 六 七 八 九",
    },
}

# 允许作为辅助标识参数名的前导标识符（不可翻译 accessibilityIdentifier，含三元表达式）
ACCESSIBILITY_ID_CTX_RE = re.compile(
    r"(?:accessibilityIdentifier|editorAccessibilityIdentifier|trailingAccessibilityID|contentAccessibilityIdentifier|accessibilityIdentifierValue|toggleAccessibilityIdentifier|trailingActionAccessibilityIdentifier|identifier)(?:\s*:\s*String)?\s*[:(=][^;\n]*$"
)
SEARCH_KEYWORDS_FILES = {
    "Features/Settings/State/MacSettingsSearchCatalog.swift",
}


def unescape_swift_string(raw: str, raw_hashes: int = 0) -> str:
    if raw_hashes > 0:
        return raw
    out: list[str] = []
    i = 0
    n = len(raw)
    while i < n:
        if raw[i] == "\\" and i + 1 < n:
            nxt = raw[i + 1]
            if nxt == "n":
                out.append("\n")
                i += 2
            elif nxt == "r":
                out.append("\r")
                i += 2
            elif nxt == "t":
                out.append("\t")
                i += 2
            elif nxt == "\\":
                out.append("\\")
                i += 2
            elif nxt == '"':
                out.append('"')
                i += 2
            elif nxt == "'":
                out.append("'")
                i += 2
            elif nxt == "0":
                out.append("\0")
                i += 2
            elif nxt == "u" and i + 2 < n and raw[i + 2] == "{":
                end = raw.find("}", i + 3)
                if end != -1:
                    out.append(chr(int(raw[i + 3 : end], 16)))
                    i = end + 1
                else:
                    out.append(raw[i])
                    i += 1
            elif nxt == "(":
                out.append("\\(")
                i += 2
            else:
                out.append(nxt)
                i += 2
        else:
            out.append(raw[i])
            i += 1
    return "".join(out)


def extract_placeholder_signature(text: str) -> Counter[str]:
    """提取格式占位符的类型多重集（忽略 %% 与位置编号，保留长度修饰与转换符）。"""
    specs: Counter[str] = Counter()
    for match in FORMAT_SPEC_RE.finditer(text):
        full = match.group(0)
        if full == "%%":
            continue
        length = match.group("len") or ""
        conv = match.group("type")
        specs[f"%{length}{conv}"] += 1
    return specs


def iter_swift_string_literals(content: str):
    """
    词法扫描 Swift 源码中的所有字符串字面量，自动跳过单行与嵌套块注释。
    Yields: (start_idx, end_idx, line_no, raw_text, unescaped_text, raw_hashes, is_multiline)
    """
    i = 0
    n = len(content)
    line_no = 1

    while i < n:
        ch = content[i]
        if ch == "\n":
            line_no += 1
            i += 1
            continue
        # 单行注释
        if content[i : i + 2] == "//":
            nl = content.find("\n", i)
            if nl == -1:
                break
            i = nl + 1
            line_no += 1
            continue
        # 嵌套块注释
        if content[i : i + 2] == "/*":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if content[i] == "\n":
                    line_no += 1
                    i += 1
                elif content[i : i + 2] == "/*":
                    depth += 1
                    i += 2
                elif content[i : i + 2] == "*/":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue

        # 字符串字面量（含 raw string #"..."# 与多行 """..."""）
        if ch == "#" or ch == '"':
            start_idx = i
            start_line = line_no
            hashes = 0
            j = i
            while j < n and content[j] == "#":
                hashes += 1
                j += 1
            if j < n and content[j] == '"':
                if content[j : j + 3] == '"""':
                    j += 3
                    if j < n and content[j] == "\n":
                        line_no += 1
                        j += 1
                    end_delim = '"""' + ("#" * hashes)
                    end = content.find(end_delim, j)
                    if end == -1:
                        break
                    raw = content[j:end]
                    line_no += raw.count("\n")
                    last_nl = raw.rfind("\n")
                    stripped = raw
                    if last_nl != -1:
                        indent = raw[last_nl + 1 :]
                        lines = raw[:last_nl].split("\n")
                        stripped = "\n".join(
                            l[len(indent) :] if l.startswith(indent) else l for l in lines
                        )
                    end_idx = end + len(end_delim)
                    yield (
                        start_idx,
                        end_idx,
                        start_line,
                        raw,
                        unescape_swift_string(stripped, hashes),
                        hashes,
                        True,
                    )
                    i = end_idx
                    continue
                else:
                    j += 1
                    buf: list[str] = []
                    interp_depth = 0
                    while j < n:
                        c = content[j]
                        if c == "\n":
                            line_no += 1
                        if interp_depth > 0:
                            if c == "(":
                                interp_depth += 1
                            elif c == ")":
                                interp_depth -= 1
                            buf.append(c)
                            j += 1
                            continue
                        if hashes == 0 and c == "\\" and j + 1 < n:
                            if content[j + 1] == "(":
                                interp_depth = 1
                                buf.append("\\(")
                                j += 2
                                continue
                            buf.append(content[j : j + 2])
                            j += 2
                            continue
                        if hashes > 0 and c == "\\" and content[j + 1 : j + 1 + hashes] == "#" * hashes and j + 1 + hashes < n and content[j + 1 + hashes] == "(":
                            interp_depth = 1
                            buf.append(content[j : j + 2 + hashes])
                            j += 2 + hashes
                            continue
                        if c == '"' and content[j + 1 : j + 1 + hashes] == "#" * hashes:
                            raw = "".join(buf)
                            end_idx = j + 1 + hashes
                            yield (
                                start_idx,
                                end_idx,
                                start_line,
                                raw,
                                unescape_swift_string(raw, hashes),
                                hashes,
                                False,
                            )
                            i = end_idx
                            break
                        buf.append(c)
                        j += 1
                    else:
                        i = n
                    continue
        i += 1


def is_in_l10n_first_arg(content: str, start_idx: int) -> bool:
    prefix = content[max(0, start_idx - 64) : start_idx]
    return bool(re.search(r"\b(?:L10n|AppLocalization)\.tr\s*\(\s*$", prefix))


def is_in_accessibility_id(content: str, start_idx: int) -> bool:
    line_start = content.rfind("\n", 0, start_idx) + 1
    line_prefix = content[line_start:start_idx]
    if ACCESSIBILITY_ID_CTX_RE.search(line_prefix):
        return True
    prefix = content[max(0, start_idx - 100) : start_idx]
    return bool(ACCESSIBILITY_ID_CTX_RE.search(prefix))


def is_in_search_keywords(rel_path: str, content: str, start_idx: int) -> bool:
    if rel_path not in SEARCH_KEYWORDS_FILES:
        return False
    # 判断是否在 keywords: [...] 或 searchKeywords 的数组返回块中
    lookback = content[max(0, start_idx - 2500) : start_idx]
    last_kw = max(lookback.rfind("keywords:"), lookback.rfind("var searchKeywords"))
    if last_kw == -1:
        return False
    tail = lookback[last_kw:]
    if "var searchKeywords" in tail:
        # 在 switch self 块内，且位于 [ ... ] 之间
        return tail.count("[") > tail.count("]")
    return tail.count("[") > tail.count("]")


def is_shell_script_in_update_service(rel_path: str, unescaped: str) -> bool:
    if rel_path != "Core/Services/AppUpdateService.swift":
        return False
    return unescaped.lstrip().startswith("#!/bin/sh")


def check_xcstrings(errors: list[str]) -> set[str]:
    if not os.path.exists(XCSTRINGS_PATH):
        errors.append(f"缺少 Localizable.xcstrings: {XCSTRINGS_PATH}")
        return set()

    with open(XCSTRINGS_PATH, "r", encoding="utf-8") as f:
        data = json.load(f)

    if data.get("sourceLanguage") != "zh-Hans":
        errors.append(f"Localizable.xcstrings sourceLanguage 必须为 zh-Hans，当前为 {data.get('sourceLanguage')!r}")

    strings = data.get("strings", {})
    allowed_langs = {"zh-Hans", "en"}
    en_cjk_allowlist = {"简体中文"}

    for key, entry in strings.items():
        locs = entry.get("localizations", {})
        extra_langs = set(locs.keys()) - allowed_langs
        if extra_langs:
            errors.append(f"xcstrings 词条 {key!r} 含非法/残留语种: {sorted(extra_langs)}")

        for lang in ("zh-Hans", "en"):
            unit = locs.get(lang, {}).get("stringUnit", {})
            val = unit.get("value", "")
            state = unit.get("state", "")
            if not isinstance(val, str) or val == "":
                errors.append(f"xcstrings 词条 {key!r} 缺少非空 {lang} 译文")
            if state != "translated":
                errors.append(f"xcstrings 词条 {key!r} 的 {lang} 状态非 translated（当前 {state!r}）")

        zh_val = locs.get("zh-Hans", {}).get("stringUnit", {}).get("value", "")
        en_val = locs.get("en", {}).get("stringUnit", {}).get("value", "")

        if zh_val and en_val:
            zh_sig = extract_placeholder_signature(zh_val)
            en_sig = extract_placeholder_signature(en_val)
            if zh_sig != en_sig:
                errors.append(
                    f"xcstrings 词条 {key!r} 占位符不匹配: zh-Hans={dict(zh_sig)} vs en={dict(en_sig)} (en={en_val!r})"
                )

            if CJK_RE.search(en_val) and en_val not in en_cjk_allowlist:
                # 仅放行在英文说明里明确引用语言自名“简体中文”的句式
                cleaned_en = en_val.replace("简体中文", "")
                if CJK_RE.search(cleaned_en):
                    errors.append(f"xcstrings 英文译文残留中文: key={key!r} -> en={en_val!r}")

    return set(strings.keys())


def check_pbxproj(errors: list[str]) -> None:
    if not os.path.exists(PBXPROJ_PATH):
        errors.append(f"缺少 project.pbxproj: {PBXPROJ_PATH}")
        return
    with open(PBXPROJ_PATH, "r", encoding="utf-8") as f:
        pbx = f.read()
    m = re.search(r"knownRegions\s*=\s*\((.*?)\);", pbx, re.S)
    if not m:
        errors.append("project.pbxproj 缺少 knownRegions 字段")
        return
    regions = [r.strip().rstrip(",").strip('"') for r in m.group(1).splitlines() if r.strip()]
    if "ru" in regions:
        errors.append(f"project.pbxproj knownRegions 仍残留俄语 ru: {regions}")
    for req in ("en", "zh-Hans"):
        if req not in regions:
            errors.append(f"project.pbxproj knownRegions 缺少 {req}: {regions}")


def check_swift_sources(xc_keys: set[str], errors: list[str]) -> tuple[int, int]:
    swift_files = sorted(glob.glob(os.path.join(SRC_ROOT, "**", "*.swift"), recursive=True))
    l10n_calls = 0
    used_keys: set[str] = set()

    russian_re = re.compile(r"Русский|\bcase\s+russian\b|\.russian\b|\"russian\"|\"俄文\"|\"俄语\"")

    for path in swift_files:
        rel = os.path.relpath(path, SRC_ROOT)
        with open(path, "r", encoding="utf-8") as f:
            content = f.read()

        # 检查俄语残留（忽略注释中解释历史回落兼容的说明，仅检查代码行）
        for line_no, line in enumerate(content.splitlines(), 1):
            stripped = line.strip()
            if stripped.startswith("//") or stripped.startswith("/*") or stripped.startswith("*"):
                continue
            code = re.sub(r"(?<!:)//.*$", "", line)
            if russian_re.search(code):
                errors.append(f"俄语残留 {rel}:{line_no}: {stripped}")

        allow_tech = TECH_STRING_ALLOWLIST.get(rel, set())

        for start_idx, end_idx, line_no, raw, unescaped, hashes, is_multiline in iter_swift_string_literals(content):
            if is_in_l10n_first_arg(content, start_idx):
                l10n_calls += 1
                used_keys.add(unescaped)
                if r"\(" in unescaped:
                    errors.append(f"L10n.tr 含未转义 Swift 插值 {rel}:{line_no}: {unescaped!r}")
                if re.search(r"%(?:\d+\$)?(?:l)?[du]", unescaped) and not re.search(r"%(?:\d+\$)?ll[du]", unescaped):
                    errors.append(f"L10n.tr 请统一使用 %lld 替代 %d/%ld/%u {rel}:{line_no}: {unescaped!r}")
                if unescaped not in xc_keys:
                    errors.append(f"Localizable.xcstrings 缺少 key ({rel}:{line_no}): {unescaped!r}")
                continue

            # 若字符串字面量包含插值 \(...)，递归提取其中嵌套的 L10n.tr(...) 并剥离已本地化插值后再检测剩余裸中文
            outer_text_for_cjk = unescaped
            if r"\(" in raw:
                nested_calls = list(
                    re.finditer(r'\b(?:L10n|AppLocalization)\.tr\s*\(\s*"((?:\\.|[^"\\])*)"', raw)
                )
                for m_nested in nested_calls:
                    nested_key = unescape_swift_string(m_nested.group(1), 0)
                    l10n_calls += 1
                    used_keys.add(nested_key)
                    if nested_key not in xc_keys:
                        errors.append(f"Localizable.xcstrings 缺少嵌套 key ({rel}:{line_no}): {nested_key!r}")
                # 剥离插值表达式中已被 L10n.tr(...) 包裹的字面量后再检测外层是否残留裸中文
                stripped_raw = re.sub(
                    r'\\\([^)]*\b(?:L10n|AppLocalization)\.tr\s*\(\s*"(?:\\.|[^"\\])*"[^)]*\)',
                    "",
                    raw,
                )
                outer_text_for_cjk = unescape_swift_string(stripped_raw, hashes)

            if not CJK_RE.search(outer_text_for_cjk):
                continue

            # 白名单豁免检查
            if unescaped == "简体中文":
                continue
            if is_in_accessibility_id(content, start_idx):
                continue
            if is_in_search_keywords(rel, content, start_idx):
                continue
            if raw in allow_tech or unescaped in allow_tech:
                continue
            if is_shell_script_in_update_service(rel, unescaped):
                continue

            snippet = outer_text_for_cjk.replace("\n", "\\n")
            if len(snippet) > 80:
                snippet = snippet[:77] + "..."
            errors.append(f"疑似遗漏硬编码中文 {rel}:{line_no}: {snippet!r}")

    return l10n_calls, len(used_keys)


def main() -> int:
    errors: list[str] = []
    xc_keys = check_xcstrings(errors)
    check_pbxproj(errors)
    l10n_calls, unique_used_keys = check_swift_sources(xc_keys, errors)

    print(f"=== Sub-Store for macOS 双语本地化校验报告 ===")
    print(f"Localizable.xcstrings 总词条数: {len(xc_keys)}")
    print(f"源码 L10n.tr 调用总次数: {l10n_calls}（覆盖 {unique_used_keys} 个唯一 key）")

    if errors:
        print(f"\n[FAIL] 发现 {len(errors)} 处本地化校验问题：")
        for err in errors[:100]:
            print(f"  - {err}")
        if len(errors) > 100:
            print(f"  ... 其余 {len(errors) - 100} 项已省略")
        return 1

    print("[PASS] 全部校验通过：无俄语残留、无缺失/空译文、占位符完全匹配、源码硬编码中文清零！")
    return 0


if __name__ == "__main__":
    sys.exit(main())
