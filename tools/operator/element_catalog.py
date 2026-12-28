from __future__ import annotations

import argparse
import json
import re
from dataclasses import dataclass
from typing import Any, Iterable


MODULE_NAME = "element-spy"
MODULE_VERSION = "1.1.0"


NODE_NAME: dict[str, list[str]] = {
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


AXIS: list[str] = [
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
    for category, values in NODE_NAME.items():
        for value in values:
            for variant in _variants(value):
                lookup[variant] = (category, value)
    return lookup


NODE_LOOKUP = _catalog_lookup()
AXIS_LOOKUP = {variant: axis for axis in AXIS for variant in _variants(axis)}


def _detect_catalog_matches(text_entries: Iterable[tuple[str, str]]) -> dict[str, list[MatchDetail]]:
    grouped: dict[str, list[MatchDetail]] = {category: [] for category in NODE_NAME}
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


def inspect_element_metadata(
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
                "catalog": NODE_NAME["Roles"],
            },
            "groups": node_name_groups,
        },
        "axis": {
            "used": [match.as_dict() for match in axis_matches],
                "count": len(axis_matches),
                "catalog": AXIS,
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
            "node_name": NODE_NAME,
            "axis": AXIS,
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


SELECTOR_SEGMENT_RE = re.compile(
    r"^(?:(?P<axis>[a-z-]+)::)?(?P<type>\*|[a-zA-Z][\w .-]*?)(?P<preds>(?:\[[^\]]+\])*)$"
)
SELECTOR_PREDICATE_RE = re.compile(
    r"\[(?P<attr>[\w-]+)(?P<op>\*=|=)(?:'(?P<single>[^']*)'|\"(?P<double>[^\"]*)\")\]"
)


SELECTOR_TYPE_ALIASES: dict[str, str] = {
    "window": "form",
    "edit": "text",
    "pane": "container",
    "group": "container",
    "header": "container",
    "headeritem": "column",
    "hyperlink": "link",
    "image": "picture",
    "document": "text",
    "tab": "tabpagelist",
    "tabitem": "tabpage",
    "treeitem": "treeiem",
    "titlebar": "tittlebar",
    "menu": "contextmenu",
    "datagrid": "table",
    "dataitem": "row",
    "spinner": "numberpicker",
    "splitbutton": "button",
    "thumb": "grip",
    "custom": "element",
}


def normalize_selector_type(node_type: str) -> str:
    lowered = (node_type or "").strip().lower()
    if lowered in SELECTOR_TYPE_ALIASES:
        return SELECTOR_TYPE_ALIASES[lowered]
    compact = _normalize(lowered)
    if compact in SELECTOR_TYPE_ALIASES:
        return SELECTOR_TYPE_ALIASES[compact]
    return ALIASES.get(compact, lowered)


@dataclass(frozen=True)
class SelectorStep:
    axis: str
    node_type: str
    predicates: tuple[tuple[str, str, str], ...]


def parse_selector(selector: str) -> list[SelectorStep]:
    text = (selector or "").strip()
    if not text:
        raise ValueError("empty selector")
    steps: list[SelectorStep] = []
    pending_axis = "descendant-or-self"
    index = 0
    while index < len(text):
        if text.startswith("//", index):
            pending_axis = "descendant-or-self"
            index += 2
            continue
        if text[index] == "/":
            pending_axis = "child"
            index += 1
            continue
        end = index
        depth = 0
        quote = ""
        while end < len(text):
            char = text[end]
            if quote:
                if char == quote:
                    quote = ""
            elif char in "'\"":
                quote = char
            elif char == "[":
                depth += 1
            elif char == "]":
                depth -= 1
            elif char == "/" and depth == 0:
                break
            end += 1
        segment = text[index:end].strip()
        index = end
        match = SELECTOR_SEGMENT_RE.match(segment)
        if not match:
            raise ValueError(f"invalid selector segment: {segment}")
        axis = match.group("axis") or pending_axis
        if axis not in AXIS:
            raise ValueError(f"unknown axis: {axis}")
        predicates = tuple(
            (
                pred.group("attr"),
                pred.group("op"),
                pred.group("single")
                if pred.group("single") is not None
                else pred.group("double"),
            )
            for pred in SELECTOR_PREDICATE_RE.finditer(match.group("preds"))
        )
        if SELECTOR_PREDICATE_RE.sub("", match.group("preds")):
            raise ValueError(f"invalid predicate in segment: {segment}")
        steps.append(
            SelectorStep(
                axis,
                normalize_selector_type(match.group("type")),
                predicates,
            )
        )
        pending_axis = "child"
    if not steps:
        raise ValueError("empty selector")
    return steps


def _node_type(node: dict[str, Any]) -> str:
    return str(node.get("type") or node.get("role") or "element").lower()


def _node_children(node: dict[str, Any]) -> list[dict[str, Any]]:
    return [child for child in node.get("children") or [] if isinstance(child, dict)]


def _walk(
    node: dict[str, Any], parent: dict[str, Any] | None = None
) -> Iterable[tuple[dict[str, Any], dict[str, Any] | None]]:
    yield node, parent
    for child in _node_children(node):
        yield from _walk(child, node)


def _axis_nodes(
    node: dict[str, Any],
    axis: str,
    parents: dict[int, dict[str, Any] | None],
    root: dict[str, Any],
) -> list[dict[str, Any]]:
    if axis == "self":
        return [node]
    if axis == "child":
        return _node_children(node)
    if axis == "parent":
        parent = parents.get(id(node))
        return [parent] if parent is not None else []
    if axis == "descendant":
        return [item for item, _ in _walk(node)][1:]
    if axis == "descendant-or-self":
        return [item for item, _ in _walk(node)]
    ancestors: list[dict[str, Any]] = []
    current = parents.get(id(node))
    while current is not None:
        ancestors.append(current)
        current = parents.get(id(current))
    if axis == "ancestor":
        return ancestors
    if axis == "ancestor-or-self":
        return [node, *ancestors]
    parent = parents.get(id(node))
    if parent is None:
        return []
    siblings = _node_children(parent)
    position = next(i for i, item in enumerate(siblings) if item is node)
    if axis == "preceding-sibling":
        return siblings[:position]
    if axis == "following-sibling":
        return siblings[position + 1 :]
    raise ValueError(f"unknown axis: {axis}")


def _matches(node: dict[str, Any], step: SelectorStep) -> bool:
    if step.node_type != "*" and _node_type(node) != step.node_type:
        return False
    for attr, op, expected in step.predicates:
        actual = node.get(attr)
        if actual is None:
            lowered = {str(key).lower(): value for key, value in node.items()}
            actual = lowered.get(attr.lower())
        if actual is None and isinstance(node.get("attributes"), dict):
            actual = node["attributes"].get(attr)
            if actual is None:
                lowered_attrs = {
                    str(key).lower(): value
                    for key, value in node["attributes"].items()
                }
                actual = lowered_attrs.get(attr.lower())
        if actual is None:
            return False
        if op == "=" and str(actual) != expected:
            return False
        if op == "*=" and expected.lower() not in str(actual).lower():
            return False
    return True


def select_elements(
    root: dict[str, Any], selector: str
) -> list[dict[str, Any]]:
    parents = {id(node): parent for node, parent in _walk(root)}
    current = [root]
    for step in parse_selector(selector):
        found: list[dict[str, Any]] = []
        seen: set[int] = set()
        for node in current:
            for candidate in _axis_nodes(node, step.axis, parents, root):
                if id(candidate) not in seen and _matches(candidate, step):
                    seen.add(id(candidate))
                    found.append(candidate)
        current = found
    return current


class ShadowTree:
    def __init__(self, root: dict[str, Any]) -> None:
        self._root = root
        self._version = 0
        self._cache: dict[str, list[dict[str, Any]]] = {}
        self._by_type: dict[str, list[dict[str, Any]]] = {}
        self.hits = 0
        self.misses = 0
        self._reindex()

    def _reindex(self) -> None:
        self._by_type = {}
        for node, _ in _walk(self._root):
            self._by_type.setdefault(_node_type(node), []).append(node)
        self._cache = {}

    @property
    def version(self) -> int:
        return self._version

    def update(self, root: dict[str, Any]) -> None:
        self._root = root
        self._version += 1
        self._reindex()

    def update_branch(self, path: list[int], subtree: dict[str, Any]) -> None:
        if not path:
            self.update(subtree)
            return
        parent = self._root
        for index in path[:-1]:
            parent = _node_children(parent)[index]
        children = parent.get("children") or []
        old = children[path[-1]]
        children[path[-1]] = subtree
        parent["children"] = children
        removed = {id(node) for node, _ in _walk(old)}
        touched_types = {_node_type(node) for node, _ in _walk(old)}
        touched_types |= {_node_type(node) for node, _ in _walk(subtree)}
        for node_type in touched_types:
            kept = [n for n in self._by_type.get(node_type, [])
                    if id(n) not in removed]
            self._by_type[node_type] = kept
        for node, _ in _walk(subtree):
            self._by_type.setdefault(_node_type(node), []).append(node)
        self._cache = {
            selector: result
            for selector, result in self._cache.items()
            if not any(id(node) in removed for node in result)
            and not any(t in selector for t in touched_types)
        }
        self._version += 1

    def query(self, selector: str) -> list[dict[str, Any]]:
        cached = self._cache.get(selector)
        if cached is not None:
            self.hits += 1
            return list(cached)
        self.misses += 1
        steps = parse_selector(selector)
        first = steps[0]
        if (
            len(steps) == 1
            and first.axis == "descendant-or-self"
            and first.node_type != "*"
        ):
            result = [
                node
                for node in self._by_type.get(first.node_type, [])
                if _matches(node, first)
            ]
        else:
            result = select_elements(self._root, selector)
        self._cache[selector] = list(result)
        return list(result)


def _build_argument_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="element-spy",
        description=(
            "Resolve Node Name and Axis debug metadata using the element catalogs "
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

    payload = inspect_element_metadata(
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
