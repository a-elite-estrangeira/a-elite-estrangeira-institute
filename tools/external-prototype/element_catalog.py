from __future__ import annotations

import argparse
import json
import re
from dataclasses import dataclass
from typing import Any, Iterable


MODULE_NAME = "ranorex-spy"
MODULE_VERSION = "1.1.0"


RANOREX_NODE_NAME: dict[str, list[str]] = {
    "Roles": [
        "button",
        "cell",
        "checkbox",
        "column",
        "combobox",
        "container",
        "contextmenu",
        "datetime",
        "desktop",
        "form",
        "grip",
        "host",
        "indicator",
        "link",
        "list",
        "listitem",
        "menubar",
        "menuitem",
        "numberpicker",
        "picture",
        "progressbar",
        "radiobutton",
        "row",
        "scrollbar",
        "separator",
        "slider",
        "statusbar",
        "table",
        "tabpage",
        "tabpagelist",
        "text",
        "tittlebar",
        "toolbar",
        "tooltip",
        "tree",
        "treeiem",
        "element",
    ],
    "CEF": [
        "cefwebelement",
        "cefwebdocument",
        "cefwebdocumentdebug",
    ],
    "Delphi": [
        "delphwin",
        "delphielement",
    ],
    "Flex": [
        "flexobject",
        "airwindow",
        "flexelem",
        "dataitem",
    ],
    "Java": [
        "applet",
        "javaelem",
        "javaitem",
    ],
    "Mobile": [
        "mobiledevice",
        "mobileuielement",
        "mobileapp",
        "togglebutton",
        "mobileform",
        "androidelement",
        "androidapp",
        "ioselement",
        "iosapp",
        "iospicker",
        "iostable",
        "iosscrollview",
        "mobilewebdocument",
        "iossegmentedcontrol",
    ],
    "MSAA": [
        "acc",
        "acctreeitem",
    ],
    "Office": [
        "wordapp",
        "worddoc",
        "excelapp",
        "worksheet",
        "workbook",
        "range",
        "shape",
        "oleobject",
        "workbook range",
    ],
    "Qt": [
        "qtelem",
        "qtitem",
        "qtwin",
    ],
    "RawText": [
        "rawtext",
        "rawimage",
        "rawtextblock",
    ],
    "SAP": [
        "sapelem",
        "sapwnd",
        "sapitem",
    ],
    "UIA": [
        "uia",
        "uiainvoke",
        "uiascrollintoview",
        "uiatoggle",
        "uiarangevalue",
        "uiavalue",
        "uiavirtualization",
        "winapp",
    ],
    "Web": [
        "webdriverdocument",
        "webdriver",
    ],
    "Win32": [
        "hwnd",
        "item",
        "delphi",
    ],
    "WinForms": [
        "control",
        "controlnet11",
    ],
    "WinForms.Core": [
        "winformscorecontrol",
    ],
    "WPF": [
        "wpfelement",
        "wpfwin32element",
        "wpfgroupelement",
    ],
    "WPF.Core": [
        "wpfcoreelement",
        "wpfcorewin32element",
        "wpfcoregroupelement",
    ],
}


RANOREX_AXIS: list[str] = [
    "child",
    "descendant-or-self",
    "ancestor",
    "self",
    "parent",
    "descendant",
    "ancestor-or-self",
    "preceding-sibling",
    "following-sibling",
]


ALIASES: dict[str, str] = {
    "titlebar": "tittlebar",
    "treeitem": "treeiem",
    "delphiwin": "delphwin",
    "uia-scrollintoview": "uiascrollintoview",
    "uia-rangevalue": "uiarangevalue",
    "uia-toggle": "uiatoggle",
    "uia-value": "uiavalue",
    "uia-virtualization": "uiavirtualization",
    "cef-web-element": "cefwebelement",
    "cef-web-document": "cefwebdocument",
    "cef-web-document-debug": "cefwebdocumentdebug",
    "mobile-web-document": "mobilewebdocument",
    "wpf-core-element": "wpfcoreelement",
    "wpf-core-win32-element": "wpfcorewin32element",
    "wpf-core-group-element": "wpfcoregroupelement",
    "winforms-core-control": "winformscorecontrol",
    "workbookrange": "workbook range",
}


HTML_ROLE_ALIASES: dict[str, str] = {
    "a": "link",
    "button": "button",
    "form": "form",
    "img": "picture",
    "li": "listitem",
    "ol": "list",
    "option": "listitem",
    "progress": "progressbar",
    "select": "combobox",
    "table": "table",
    "tbody": "container",
    "td": "cell",
    "textarea": "text",
    "th": "column",
    "tr": "row",
    "ul": "list",
}


INPUT_ROLE_ALIASES: dict[str, str] = {
    "button": "button",
    "checkbox": "checkbox",
    "date": "datetime",
    "datetime-local": "datetime",
    "image": "picture",
    "month": "datetime",
    "number": "numberpicker",
    "radio": "radiobutton",
    "range": "slider",
    "submit": "button",
    "text": "text",
    "time": "datetime",
    "week": "datetime",
}


@dataclass(frozen=True)
class MatchDetail:
    value: str
    category: str
    source: str
    evidence: str

    def as_dict(self) -> dict[str, str]:
        return {
            "value": self.value,
            "category": self.category,
            "source": self.source,
            "evidence": self.evidence,
        }


TOKEN_SPLIT_RE = re.compile(r"[^a-z0-9_.-]+", re.IGNORECASE)
CAMEL_CASE_RE = re.compile(r"(?<=[a-z0-9])(?=[A-Z])")


def _normalize(text: str) -> str:
    lowered = CAMEL_CASE_RE.sub(" ", text or "").strip().lower()
    compact = TOKEN_SPLIT_RE.sub("", lowered)
    if compact in ALIASES:
        return ALIASES[compact]
    return compact


def _variants(text: str) -> set[str]:
    raw = (text or "").strip().lower()
    compact = _normalize(raw)
    dashed = TOKEN_SPLIT_RE.sub("-", raw).strip("-")
    dotted = TOKEN_SPLIT_RE.sub(".", raw).strip(".")
    underscored = TOKEN_SPLIT_RE.sub("_", raw).strip("_")
    phrase = TOKEN_SPLIT_RE.sub(" ", raw).strip()
    variants = {item for item in {raw, compact, dashed, dotted, underscored, phrase} if item}
    if compact in ALIASES:
        variants.add(ALIASES[compact])
    return variants


def _evidence_terms(text: str) -> set[str]:
    raw = CAMEL_CASE_RE.sub(" ", text or "").strip().lower()
    terms: set[str] = set()
    if not raw:
        return terms

    terms.update(_variants(raw))
    for piece in TOKEN_SPLIT_RE.split(raw):
        if piece:
            terms.update(_variants(piece))
    return {term for term in terms if term}


def _flatten(value: Any, prefix: str = "") -> list[tuple[str, str]]:
    items: list[tuple[str, str]] = []
    if value is None:
        return items
    if isinstance(value, dict):
        for key, nested in value.items():
            path = f"{prefix}.{key}" if prefix else str(key)
            items.extend(_flatten(nested, path))
        return items
    if isinstance(value, (list, tuple, set)):
        for index, nested in enumerate(value):
            path = f"{prefix}[{index}]" if prefix else f"[{index}]"
            items.extend(_flatten(nested, path))
        return items
    items.append((prefix or "value", str(value)))
    return items


def _unique_preserve_order(values: Iterable[str]) -> list[str]:
    ordered: list[str] = []
    seen: set[str] = set()
    for value in values:
        if value and value not in seen:
            ordered.append(value)
            seen.add(value)
    return ordered


def _infer_role_hints(node_name: str | None, attributes: dict[str, Any] | None) -> list[str]:
    attributes = attributes or {}
    hints: list[str] = []

    tag = _normalize(node_name or "")
    if tag:
        mapped = HTML_ROLE_ALIASES.get(tag)
        if mapped:
            hints.append(mapped)

        if tag == "input":
            input_type = _normalize(str(attributes.get("type") or "text"))
            mapped_input = INPUT_ROLE_ALIASES.get(input_type)
            if mapped_input:
                hints.append(mapped_input)

    explicit_role = _normalize(str(attributes.get("role") or ""))
    if explicit_role:
        hints.append(explicit_role)

    return _unique_preserve_order(hints)


def _catalog_lookup() -> dict[str, tuple[str, str]]:
    lookup: dict[str, tuple[str, str]] = {}
    for category, values in RANOREX_NODE_NAME.items():
        for value in values:
            for variant in _variants(value):
                lookup[variant] = (category, value)
    return lookup


NODE_LOOKUP = _catalog_lookup()
AXIS_LOOKUP = {variant: axis for axis in RANOREX_AXIS for variant in _variants(axis)}


def _detect_catalog_matches(text_entries: Iterable[tuple[str, str]]) -> dict[str, list[MatchDetail]]:
    grouped: dict[str, list[MatchDetail]] = {category: [] for category in RANOREX_NODE_NAME}
    seen: set[tuple[str, str, str]] = set()

    for source, raw in text_entries:
        evidence_pool = _evidence_terms(raw)

        for evidence in evidence_pool:
            if evidence in NODE_LOOKUP:
                category, canonical = NODE_LOOKUP[evidence]
                key = (category, canonical, source)
                if key not in seen:
                    grouped[category].append(
                        MatchDetail(
                            value=canonical,
                            category=category,
                            source=source,
                            evidence=evidence,
                        )
                    )
                    seen.add(key)

    return grouped


def _looks_like_xpath(text: str) -> bool:
    stripped = (text or "").strip()
    if not stripped:
        return False
    return (
        stripped.startswith(("/", ".", "("))
        or "::" in stripped
        or stripped.startswith("xpath=")
        or stripped.startswith(".//")
        or stripped.startswith("//")
        or stripped.startswith("./")
        or stripped.startswith("../")
    )


def _looks_like_css_path(text: str) -> bool:
    stripped = (text or "").strip()
    if not stripped or _looks_like_xpath(stripped):
        return False
    return " > " in stripped or ":nth-of-type(" in stripped or "#" in stripped or stripped.startswith(("[", "*"))


def _infer_xpath_axes(text: str) -> list[tuple[str, str]]:
    stripped = (text or "").strip()
    if not _looks_like_xpath(stripped):
        return []

    detected: list[tuple[str, str]] = []
    lowered = stripped.lower()

    if "ancestor-or-self::" in lowered:
        detected.append(("ancestor-or-self", "ancestor-or-self::"))
    if "ancestor::" in lowered:
        detected.append(("ancestor", "ancestor::"))
    if "descendant-or-self::" in lowered or "//" in stripped:
        detected.append(("descendant-or-self", "//"))
    if "descendant::" in lowered:
        detected.append(("descendant", "descendant::"))
    if "preceding-sibling::" in lowered:
        detected.append(("preceding-sibling", "preceding-sibling::"))
    if "following-sibling::" in lowered:
        detected.append(("following-sibling", "following-sibling::"))
    if "parent::" in lowered or ".." in stripped:
        detected.append(("parent", ".." if ".." in stripped else "parent::"))
    if "self::" in lowered or stripped == "." or stripped.startswith("./"):
        detected.append(("self", "self::" if "self::" in lowered else "."))
    if re.search(r"(?<!/)/(?!/)", stripped):
        detected.append(("child", "/"))

    return detected


def _infer_css_axes(text: str) -> list[tuple[str, str]]:
    stripped = (text or "").strip()
    if not _looks_like_css_path(stripped):
        return []

    detected: list[tuple[str, str]] = []
    if " > " in stripped:
        detected.append(("child", ">"))
    return detected


def _append_axis_match(
    matches: list[MatchDetail],
    seen: set[tuple[str, str]],
    *,
    canonical: str,
    source: str,
    evidence: str,
) -> None:
    key = (canonical, source)
    if key in seen:
        return

    matches.append(
        MatchDetail(
            value=canonical,
            category="Axis",
            source=source,
            evidence=evidence,
        )
    )
    seen.add(key)


def _detect_axis_matches(text_entries: Iterable[tuple[str, str]]) -> list[MatchDetail]:
    matches: list[MatchDetail] = []
    seen: set[tuple[str, str]] = set()
    for source, raw in text_entries:
        evidence_pool = _evidence_terms(raw)
        for evidence in evidence_pool:
            if evidence in AXIS_LOOKUP:
                canonical = AXIS_LOOKUP[evidence]
                _append_axis_match(
                    matches,
                    seen,
                    canonical=canonical,
                    source=source,
                    evidence=evidence,
                )

        for canonical, evidence in _infer_xpath_axes(raw):
            _append_axis_match(
                matches,
                seen,
                canonical=canonical,
                source=source,
                evidence=evidence,
            )

        for canonical, evidence in _infer_css_axes(raw):
            _append_axis_match(
                matches,
                seen,
                canonical=canonical,
                source=source,
                evidence=evidence,
            )
    return matches


def inspect_ranorex_metadata(
    *,
    locator: str | None = None,
    node_name: str | None = None,
    role_hint: str | None = None,
    technology_hint: str | None = None,
    axis_hint: str | None = None,
    attributes: dict[str, Any] | None = None,
    extra: Any = None,
    include_catalog: bool = True,
    include_evidence_pool: bool = True,
) -> dict[str, Any]:
    text_entries: list[tuple[str, str]] = []
    attributes = attributes or {}

    if locator:
        text_entries.append(("locator", locator))
    if node_name:
        text_entries.append(("node_name", node_name))
    if role_hint:
        text_entries.append(("role_hint", role_hint))
    for index, inferred_role in enumerate(_infer_role_hints(node_name, attributes)):
        text_entries.append((f"role_hint_inferred[{index}]", inferred_role))
    if technology_hint:
        text_entries.append(("technology_hint", technology_hint))
    if axis_hint:
        text_entries.append(("axis_hint", axis_hint))
    if attributes:
        text_entries.extend(_flatten(attributes, "attributes"))
    if extra is not None:
        text_entries.extend(_flatten(extra, "extra"))

    catalog_matches = _detect_catalog_matches(text_entries)
    axis_matches = _detect_axis_matches(text_entries)

    used_roles = [match.as_dict() for match in catalog_matches.get("Roles", [])]
    node_name_groups = {
        category: {
            "used": [match.as_dict() for match in matches],
            "count": len(matches),
        }
        for category, matches in catalog_matches.items()
    }

    payload: dict[str, Any] = {
        "module": MODULE_NAME,
        "version": MODULE_VERSION,
        "summary": {
            "matched_categories": [
                category for category, matches in catalog_matches.items() if matches
            ],
            "matched_roles": _unique_preserve_order([match["value"] for match in used_roles]),
            "matched_axis": _unique_preserve_order([match.value for match in axis_matches]),
        },
        "node_name": {
            "Roles": {
                "used": used_roles,
                "count": len(used_roles),
                "catalog": RANOREX_NODE_NAME["Roles"],
            },
            "groups": node_name_groups,
        },
        "axis": {
            "used": [match.as_dict() for match in axis_matches],
                "count": len(axis_matches),
                "catalog": RANOREX_AXIS,
            },
        "input": {
            "locator": locator,
            "node_name": node_name,
            "role_hint": role_hint,
            "technology_hint": technology_hint,
            "axis_hint": axis_hint,
            "attributes": attributes,
            "extra": extra,
        },
    }

    if include_catalog:
        payload["catalog"] = {
            "node_name": RANOREX_NODE_NAME,
            "axis": RANOREX_AXIS,
            "aliases": ALIASES,
        }

    if include_evidence_pool:
        payload["evidence_pool"] = [
            {
                "source": source,
                "raw": raw,
                "variants": sorted(_variants(raw)),
                "terms": sorted(_evidence_terms(raw)),
            }
            for source, raw in text_entries
        ]

    return payload


def _build_argument_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="ranorex-spy",
        description=(
            "Resolve Node Name and Axis debug metadata using the Ranorex-style catalogs "
            "defined for Roles, technology groups, and axis relationships."
        ),
    )
    parser.add_argument("--locator", help="Locator string to inspect.")
    parser.add_argument("--node-name", dest="node_name", help="Node name string to inspect.")
    parser.add_argument("--role-hint", help="Optional direct role hint.")
    parser.add_argument("--technology-hint", help="Optional technology group hint.")
    parser.add_argument("--axis-hint", help="Optional direct axis hint.")
    parser.add_argument(
        "--attributes-json",
        dest="attributes_json",
        help="Optional JSON object with attributes to inspect.",
    )
    parser.add_argument(
        "--extra-json",
        dest="extra_json",
        help="Optional JSON payload with any extra debug fields to inspect.",
    )
    return parser


def _safe_load_json(raw: str | None) -> Any:
    if not raw:
        return None
    return json.loads(raw)


def main() -> None:
    parser = _build_argument_parser()
    args = parser.parse_args()

    payload = inspect_ranorex_metadata(
        locator=args.locator,
        node_name=args.node_name,
        role_hint=args.role_hint,
        technology_hint=args.technology_hint,
        axis_hint=args.axis_hint,
        attributes=_safe_load_json(args.attributes_json) or {},
        extra=_safe_load_json(args.extra_json),
    )
    print(json.dumps(payload, indent=4, ensure_ascii=False))


if __name__ == "__main__":
    main()
