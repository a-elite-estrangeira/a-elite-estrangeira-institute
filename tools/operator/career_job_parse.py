from __future__ import annotations

import re

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import _cap_str


JOB_PROFILE_TERMS = (
    "elixir", "phoenix", "rust", "surface automation", "automation",
    "security", "detection", "siem", "technical leadership", "remote",
)
JOB_FILTER_VALUES = {
    "date_posted": ("any_time", "past_24_hours", "past_week", "past_month"),
    "experience_level": ("entry_level", "senior", "manager",
                         "director", "executive"),
    "job_type": ("full_time", "part_time", "contract",
                 "internship", "volunteer"),
    "remote": ("on_site", "remote", "hybrid"),
    "sort_by": ("most_relevant", "most_recent"),
}
JOB_FILTER_LABELS = {
    "date_posted": {
        "any_time": ("Any time", "Qualquer momento"),
        "past_24_hours": ("Past 24 hours", "Últimas 24 horas"),
        "past_week": ("Past week", "Última semana"),
        "past_month": ("Past month", "Último mês"),
    },
    "experience_level": {
        "entry_level": ("Entry-level", "Entry level", "Júnior"),
        "senior": ("Senior", "Sênior"),
        "manager": ("Manager", "Gerente"),
        "director": ("Director", "Diretor"),
        "executive": ("Executive", "Executivo"),
    },
    "job_type": {
        "full_time": ("Full-time", "Tempo integral"),
        "part_time": ("Part-time", "Meio período"),
        "contract": ("Contract", "Contrato"),
        "internship": ("Internship", "Estágio"),
        "volunteer": ("Volunteer", "Voluntário"),
    },
    "remote": {
        "on_site": ("On-site", "Presencial"),
        "remote": ("Remote", "Remoto"),
        "hybrid": ("Hybrid", "Híbrido"),
    },
    "sort_by": {
        "most_relevant": ("Most relevant", "Mais relevantes"),
        "most_recent": ("Most recent", "Mais recentes"),
    },
    "easy_apply": {True: ("Easy Apply", "Candidatura simplificada")},
    "under_10_applicants": {
        True: ("Under 10 applicants", "Menos de 10 candidatos")},
}
JOB_PHASES = ("all", "configure_filters", "search", "collect", "apply")
JOB_FILTER_CHIPS = {
    "date_posted": ("Filter by Date posted",),
    "remote": ("Filter by Workplace type",),
    "experience_level": ("Filter by Experience level",),
    "job_type": ("Filter by Employment type",),
}
JOB_MAX_ATTEMPTS = 3
JOB_APPLY_MAX_ATTEMPTS = 3
JOB_APPLY_MAX_STEPS = 14
JOB_CHROME = {
    "jobs", "search", "all filters", "todos os filtros", "easy apply",
    "candidatura simplificada", "apply", "candidatar-se", "save", "salvar",
    "share", "compartilhar", "next", "avançar", "back", "voltar",
    "review", "revisar", "submit application", "enviar candidatura",
    "date posted", "data de publicação", "experience level",
    "nível de experiência", "job type", "tipo de vaga", "remote",
    "sort by", "ordenar por", "most relevant", "mais relevantes",
    "most recent", "mais recentes", "preferences", "preferências",
    "home", "início", "my network", "minha rede", "messaging",
    "mensagens", "notifications", "notificações", "me", "eu",
    "for business", "job search", "search jobs", "location",
    "city, state, or zip code", "show results", "exibir resultados",
    "clear all", "limpar tudo", "done", "concluir", "dismiss",
    "close", "fechar", "application sent", "candidatura enviada",
    "applied", "candidatura realizada", "promoted", "promovido",
    "actively recruiting", "recrutando ativamente",
    "describe the job you want", "jobs filters", "sign in", "log in",
    "checkpoint", "security checkpoint", "filter by jobs",
    "filter by date posted", "filter by company",
    "filter by easy apply", "filter by workplace type",
    "filter by experience level", "filter by employment type",
    "filter by under 10 applicants", "filter by verified",
    "how ai search works", "are these results helpful?",
    "is this information helpful?",
    "your feedback helps us improve search results.", "0 notifications",
    "we had trouble finding exact matches, but here are results that "
    "share similar criteria with your search.",
}
JOB_POSTED = re.compile(
    r"^(\d+\s*(minute|hour|day|week|month)s?\s+ago|just now|"
    r"reposted\b.*|há\s+.+|agora mesmo)$", re.IGNORECASE)
JOB_RESULTS_COUNT = re.compile(
    r"([\d][\d.,]*)\s*(results|resultados)\b", re.IGNORECASE)
JOB_QUESTION = re.compile(
    r"(\?|how many years|years of experience|salary|expected pay|"
    r"compensation|authorized to work|work authorization|visa|"
    r"sponsorship|notice period|anos de experiência|salário|"
    r"autorização de trabalho|pretensão)", re.IGNORECASE)
JOB_CONFIRMATIONS = (
    "application sent", "your application was sent",
    "candidatura enviada", "sua candidatura foi enviada",
)
JOB_STAGE = re.compile(
    r"(?:step|etapa|page|página)?\s*(\d+)\s*(?:/|of|de)\s*(\d+)"
    r"\s*(?:pages|páginas|steps|etapas)?\b", re.IGNORECASE)
JOB_TRACKER_COUNT = re.compile(
    r"^(saved|in progress|applied|interview|archived|salvas|"
    r"em andamento|candidaturas|entrevista|arquivadas)"
    r"\s*[·•.\-:]?\s*(\d+)$", re.IGNORECASE)


def parse_modal_stage(names):
    for name in names or []:
        text = str(name).strip()
        if len(text) > 40:
            continue
        match = JOB_STAGE.fullmatch(text)
        if match:
            stage, total = int(match.group(1)), int(match.group(2))
            if 1 <= stage <= total <= 12:
                return {"stage": stage, "stage_total": total,
                        "label": f"{stage}/{total}"}
    return None


def parse_tracker_counts(names):
    counts = {}
    for name in names or []:
        match = JOB_TRACKER_COUNT.match(str(name).strip())
        if match:
            counts[match.group(1).lower()] = int(match.group(2))
    return counts


def _job_text(value, name, limit, required=False):
    if value is None:
        value = ""
    if not isinstance(value, str):
        raise ValueError(f"job_search {name} must be a string")
    text = value.strip()
    if required and not text:
        raise ValueError(f"job_search {name} must not be empty")
    if len(text) > limit or "\x00" in text or "\n" in text or "\r" in text:
        raise ValueError(f"job_search {name} is too long or invalid")
    return text


def _job_int(value, name, low, high, default):
    if value is None:
        return default
    if isinstance(value, bool) or not isinstance(value, int) \
            or not low <= value <= high:
        raise ValueError(
            f"job_search {name} must be an integer {low}-{high}")
    return value


def validate_job_search(payload):
    if not isinstance(payload, dict):
        raise ValueError("job_search payload must be an object")
    allowed = {"query", "location", "filters", "limit", "terms", "phase",
               "apply", "max_applications", "answers"}
    unknown = sorted(set(payload) - allowed)
    if unknown:
        raise ValueError(
            f"job_search keys not allowed: {', '.join(unknown)}")
    query = _job_text(payload.get("query"), "query", 120, required=True)
    location = _job_text(payload.get("location"), "location", 80)
    limit = _job_int(payload.get("limit"), "limit", 1, 50, 25)
    max_applications = _job_int(payload.get("max_applications"),
                                 "max_applications", 1, 10, 10)
    phase = payload.get("phase", "all")
    if phase not in JOB_PHASES:
        raise ValueError(
            f"job_search phase must be one of {', '.join(JOB_PHASES)}")
    apply_jobs = payload.get("apply", False)
    if not isinstance(apply_jobs, bool):
        raise ValueError("job_search apply must be a boolean")
    terms = payload.get("terms", list(JOB_PROFILE_TERMS))
    if not isinstance(terms, list) or not 1 <= len(terms) <= 24:
        raise ValueError("job_search terms must be a list of 1-24 terms")
    clean_terms = []
    for term in terms:
        text = _job_text(term, "term", 40, required=True).lower()
        if text not in clean_terms:
            clean_terms.append(text)
    raw_filters = payload.get("filters", {})
    if not isinstance(raw_filters, dict):
        raise ValueError("job_search filters must be an object")
    filter_keys = set(JOB_FILTER_VALUES) | {"easy_apply",
                                            "under_10_applicants"}
    unknown_filters = sorted(set(raw_filters) - filter_keys)
    if unknown_filters:
        raise ValueError(
            "job_search filters not allowed: "
            + ", ".join(unknown_filters))
    filters = {}
    for key, values in JOB_FILTER_VALUES.items():
        if key not in raw_filters:
            continue
        value = raw_filters[key]
        if key in ("date_posted", "sort_by"):
            if value not in values:
                raise ValueError(
                    f"job_search filter {key} must be one of "
                    + ", ".join(values))
            filters[key] = value
        else:
            if not isinstance(value, list) or len(value) > len(values) \
                    or any(item not in values for item in value) \
                    or len(set(value)) != len(value):
                raise ValueError(
                    f"job_search filter {key} must be a list drawn from "
                    + ", ".join(values))
            if value:
                filters[key] = list(value)
    for key in ("easy_apply", "under_10_applicants"):
        if key in raw_filters:
            if not isinstance(raw_filters[key], bool):
                raise ValueError(f"job_search filter {key} must be boolean")
            filters[key] = raw_filters[key]
    if apply_jobs and "easy_apply" not in filters:
        filters["easy_apply"] = True
    raw_answers = payload.get("answers", {})
    if not isinstance(raw_answers, dict) \
            or set(raw_answers) - {"phone", "location", "questions"}:
        raise ValueError(
            "job_search answers must be an object with "
            "phone/location/questions")
    answers = {}
    if raw_answers.get("phone"):
        answers["phone"] = _job_text(raw_answers["phone"], "phone", 32)
    if raw_answers.get("location"):
        answers["location"] = _job_text(
            raw_answers["location"], "location answer", 120)
    raw_questions = raw_answers.get("questions", {})
    if not isinstance(raw_questions, dict) \
            or len(raw_questions) > 12:
        raise ValueError(
            "job_search answers.questions must be an object of "
            "at most 12 question/answer pairs")
    questions = {}
    for question, answer in raw_questions.items():
        questions[_job_text(question, "question", 200, required=True)] = \
            _job_text(answer, "answer", 200, required=True)
    if questions:
        answers["questions"] = questions
    return {"query": query, "location": location, "filters": filters,
            "limit": limit, "terms": clean_terms, "phase": phase,
            "apply": apply_jobs, "max_applications": max_applications,
            "answers": answers}


def _job_segments(names):
    segments = []
    for name in names or []:
        for part in re.split(r"[\n\r]+|\s+·\s+|\s+\|\s+", str(name or "")):
            text = part.strip(" \t-–—")
            if text and (not segments or segments[-1] != text):
                segments.append(text)
    return segments


def _job_is_location(text):
    lowered = text.lower()
    if lowered in ("remote", "hybrid", "on-site", "remoto", "híbrido",
                   "presencial"):
        return True
    markers = ("(remote)", "(hybrid)", "(on-site)", "(remoto)",
               "(híbrido)", "(presencial)")
    if any(marker in lowered for marker in markers):
        return True
    return "," in text and len(text) <= 60 \
        and bool(re.search(r",\s*[A-Z]{2}\b", text))


JOB_TITLE_KEYWORDS = {
    "engineer", "developer", "manager", "architect", "lead",
    "specialist", "analyst", "designer", "scientist", "consultant",
    "administrator", "programmer", "devops", "sre", "full-stack",
    "fullstack", "backend", "back-end", "frontend", "front-end",
    "software", "engenheiro", "desenvolvedor", "especialista",
    "gerente", "líder", "arquiteto", "analista",
}
JOB_TITLE_PREFIX = {
    "senior", "sênior", "junior", "júnior", "pleno", "staff",
    "principal", "lead", "head", "software", "backend", "back-end",
    "frontend", "front-end", "full-stack", "fullstack", "platform",
    "data", "security", "cloud", "elixir", "phoenix", "rust",
    "python", "java", "react", "node", "devops", "site",
    "reliability", "systems", "network", "application", "product",
    "technical", "engineering", "de", "da", "do",
}
JOB_TITLE_CONTINUATION = JOB_TITLE_PREFIX | {
    "engineer", "developer", "manager", "architect", "i", "ii",
    "iii", "iv", "aws",
}
JOB_CARD_BUTTON = re.compile(
    r"^(?:Selected,\s*)?(?P<head>.+?)\s+Dismiss\s+.+?\s+job\s+"
    r"(?:Posted\s+)?(?P<tail>.+)$",
    re.IGNORECASE)
JOB_KNOWN_PLACES = {
    "são paulo", "rio de janeiro", "belo horizonte", "porto alegre",
    "new york", "san francisco", "los angeles", "buenos aires",
    "mexico city", "santa catarina", "rio grande do sul",
    "minas gerais", "distrito federal",
}
JOB_WORKPLACE = re.compile(
    r"\((Remote|Hybrid|On-site|Remoto|Híbrido|Presencial)\)\s*$",
    re.IGNORECASE)


def _split_title_company(head):
    tokens = head.split()
    keyword = None
    for position, token in enumerate(tokens):
        if re.sub(r"\([ao]\)$", "", token.strip(",").lower()) in JOB_TITLE_KEYWORDS:
            keyword = position
            break
    if tokens and re.sub(r"\([ao]\)$", "", tokens[0].strip(",").lower()) in JOB_TITLE_KEYWORDS:
        keyword = 0
    if keyword is None:
        return head.strip(), ""
    start = keyword
    while start > 0:
        previous = tokens[start - 1].strip("(),").lower()
        if previous in JOB_TITLE_PREFIX or "+" in tokens[start - 1]:
            start -= 1
        else:
            break
    if start > 0:
        return " ".join(tokens[start:]), " ".join(tokens[:start])
    end = keyword + 1
    while end < len(tokens):
        token = tokens[end]
        clean = re.sub(r"\([ao]\)$", "", token.strip(",").lower())
        if token.startswith("(") or clean in JOB_TITLE_CONTINUATION \
                or "+" in token or token.endswith(","):
            end += 1
        else:
            break
    return " ".join(tokens[:end]), " ".join(tokens[end:])


def _strip_location(text, min_keep=1):
    match = JOB_WORKPLACE.search(text)
    if not match:
        return text.strip(), ""
    workplace = match.group(0).strip()
    words = text[:match.start()].strip().split()
    if len(words) <= min_keep:
        return text.strip(), ""
    comma = next((position for position, word in enumerate(words)
                  if word.endswith(",")), None)
    if comma is not None:
        start = max(min_keep, comma - 1)
    elif len(words) - min_keep >= 3 and \
            " ".join(words[-3:]).lower() in JOB_KNOWN_PLACES:
        start = len(words) - 3
    elif len(words) - min_keep >= 2 and \
            " ".join(words[-2:]).lower() in JOB_KNOWN_PLACES:
        start = len(words) - 2
    else:
        start = len(words) - 1
    location = " ".join(words[start:]) + " " + workplace
    return " ".join(words[:start]), location


def _parse_card_button(name):
    match = JOB_CARD_BUTTON.match(str(name or "").strip())
    if not match:
        return None
    head = match.group("head").strip()
    tail = match.group("tail").strip()
    verified = "(verified job)" in head.lower()
    head = re.sub(r"\(Verified job\)", "", head,
                  flags=re.IGNORECASE).strip()
    head = re.sub(r"\s+", " ", head)
    title, company = _split_title_company(head)
    location = ""
    if company:
        company, location = _strip_location(company, min_keep=1)
        if not location:
            title, location = _strip_location(title, min_keep=1)
    else:
        title, location = _strip_location(title, min_keep=1)
    posted_match = re.match(
        r"(\d+\s*(?:minute|hour|day|week|month)s?\s+ago|just now|"
        r"viewed|reposted\b[^·]*)", tail, re.IGNORECASE)
    return {"title": title, "company": company, "location": location,
            "posted": posted_match.group(1).strip() if posted_match else "",
            "easy_apply": "easy apply" in tail.lower()
            or "candidatura simplificada" in tail.lower(),
            "applied": bool(re.search(r"\bapplied\b", tail,
                                      re.IGNORECASE)),
            "verified": verified}


def parse_job_cards(names):
    cards = []
    rest = []
    for name in names or []:
        card = _parse_card_button(name)
        if card and card["title"]:
            cards.append(card)
        else:
            rest.append(name)
    current = None

    def flush():
        nonlocal current
        if current and current["title"] and current["company"] \
                and current["location"] and (
                current["posted"] or current["easy_apply"]):
            cards.append(current)
        current = None

    def start(title):
        match = re.match(r"^(.{3,80}?)\s+at\s+(.{2,60})$", title)
        card = {"title": title, "company": "", "location": "",
                "posted": "", "easy_apply": False, "applied": False,
                "verified": False}
        if match and not _job_is_location(title):
            card["title"] = match.group(1).strip()
            card["company"] = match.group(2).strip()
        return card

    for segment in _job_segments(rest):
        lowered = segment.lower()
        if lowered in ("remote", "remoto", "hybrid", "híbrido",
                       "on-site", "presencial"):
            if current and not current["location"]:
                current["location"] = segment
            continue
        if (lowered in JOB_CHROME or lowered.startswith("filter by ")
                or lowered.startswith("location ")) and lowered not in (
                "easy apply", "candidatura simplificada", "applied",
                "candidatura realizada"):
            if current and current["company"]:
                flush()
            continue
        if len(segment) > 160 or JOB_RESULTS_COUNT.search(segment) \
                or lowered.startswith("dismiss "):
            continue
        if lowered in ("easy apply", "candidatura simplificada"):
            if current:
                current["easy_apply"] = True
            continue
        if lowered in ("applied", "candidatura realizada"):
            if current:
                current["applied"] = True
            continue
        if JOB_POSTED.match(segment):
            if current and not current["posted"]:
                current["posted"] = segment
            continue
        if current is None:
            current = start(segment)
            continue
        if not current["company"] and not _job_is_location(segment):
            current["company"] = segment
            continue
        if not current["location"] and _job_is_location(segment):
            current["location"] = segment
            continue
        if current["company"]:
            flush()
            current = start(segment)
            continue
        current["company"] = segment
    flush()
    deduped = []
    seen = set()
    for card in cards:
        key = (card["title"].lower(), card["company"].lower())
        if key not in seen:
            seen.add(key)
            deduped.append(card)
    return deduped


def match_job(title, terms):
    if isinstance(title, dict):
        text = " ".join(str(title.get(field) or "") for field in
                        ("title", "company", "location")).lower()
    else:
        text = str(title or "").lower()
    matched = []
    for term in terms or []:
        clean = str(term or "").strip().lower()
        if not clean:
            continue
        if " " in clean:
            found = clean in text
        else:
            found = bool(re.search(
                r"(?<![a-z0-9])" + re.escape(clean) + r"(?![a-z0-9])",
                text))
        if found and clean not in matched:
            matched.append(clean)
    total = len([term for term in terms or [] if str(term).strip()])
    return {"score": len(matched), "matched_terms": matched,
            "ratio": round(len(matched) / total, 3) if total else 0.0}


class _JobFailure(Exception):
    def __init__(self, error, ring, stop=None):
        super().__init__(error)
        self.error = _cap_str(error, 500)
        self.ring = ring
        self.stop = stop


def _job_selector_text(text):
    return str(text or "").replace("'", "").strip()[:80]


JOB_SELECTOR = re.compile(
    r"//(?P<role>[a-z*]+)(?:\[name(?P<op>\*?=)'(?P<name>[^']*)'\])?$")
