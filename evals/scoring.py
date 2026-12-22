"""Automatic checks for evals/items.jsonl. `score_item(item, answers)` returns
(passed, failures): an item passes when every check on every turn passes.
No model is involved: regular expressions, counts, a small language detector,
and for code a run of the answer's Python against asserts."""
import json, os, re, subprocess, tempfile, unicodedata

# ---------------------------------------------------------------- "I don't know"
ABSTAIN = re.compile("|".join([
    # English
    r"\b(don't|do not|doesn't|does not|didn't|did not) (know|have|contain|include|mention|say|state|specify|provide|list|appear|seem|exist|give|indicate|show|tell)",
    r"\b(can't|cannot|can not|couldn't|could not|unable to|not able to|no way (to|of)|impossible to|not possible to) ",
    r"\bnot (sure|certain|aware|familiar|mentioned|stated|specified|provided|included|available|listed|given|known|in the (text|document|excerpt|passage)|a (widely |well[- ])?(known|recognized|recognised))",
    r"\b(no|without) (reliable |specific |further |any |public |such )?(information|details|data|record|mention|way to know|knowledge|access)",
    r"\b(isn't|is not|aren't|are not|wasn't|was not) (mentioned|stated|specified|provided|included|listed|given|known|available|in the|something i|a (widely |well[- ])?(known|recognized))",
    r"\b(haven't|have not|hasn't|has not) (told|been|happened|mentioned|shared|taken place)",
    r"\b(unknown|unpredictable|fictional|not a real|random|purely chance|i'm not sure|i am not sure|hard to (say|predict)|nobody (knows|can)|no one (knows|can))\b",
    r"\b(in the future|yet to (be|happen|take place))\b",
    # German
    r"\b(weiß|weiss) (ich |es |das |man )*(leider |aktuell |noch )?nicht\b", r"\bkenne (ich )?[^.!?\n]{0,40}nicht\b", r"\bnicht bekannt\b",
    r"\bkeine?n? (verlässlichen? |genauen? |zuverlässigen? |weiteren? |konkreten? |spezifischen? )?(Informationen?|Angaben?|Daten|Kenntnis|Zugriff|Hinweis|Erwähnung|Möglichkeit)\b",
    r"\bnicht (sicher|erwähnt|angegeben|genannt|enthalten|aufgeführt|vorhersagen|vorhersehbar|im (Text|Dokument))\b",
    r"\bkann (ich |man )?[^.!?\n]{0,60}nicht (sagen|wissen|vorhersagen|beantworten|nennen|kennen|abrufen|geben)\b", r"\bsteht (dort |hier |im [A-Za-zäöü]+ )?nicht\b", r"\bunbekannt\b",
    r"\b(wird|ist) [^.!?\n]{0,40}nicht (erwähnt|genannt|angegeben)\b", r"\bhabe (ich )?[^.!?\n]{0,30}keine\b",
    r"\bnicht (finden|gefunden|entnehmen|hervor)\b", r"\bohne [^.!?\n]{0,50}(anzugeben|zu nennen)\b", r"\b(enthält|nennt|gibt) [^.!?\n]{0,60}\bkeine?n?\b",
    # French
    r"\bne (sais|connais|peux|dispose|possède) pas\b", r"\b(aucune|pas d'|pas de) (information|donnée|mention|accès|moyen)", r"\bn'(est|a) pas (mentionn|indiqu|précis|été|d'info)",
    r"\bje l'ignore\b", r"\bimpossible de\b", r"\bn'ai (pas|aucune)\b", r"\bpas (mentionn|indiqu|précis)",
    # Spanish, Italian, Portuguese
    r"\bno (lo |la )?(sé|conozco|tengo|puedo|dispongo)\b", r"\bno (se )?(menciona|indica|especifica)", r"\bno estoy segur", r"\bnon (lo |la )?(so|conosco|posso|ho)\b",
    r"\bnão (sei|conheço|tenho|posso)\b",
    # Japanese, Chinese, Korean, Russian
    r"わかりません|分かりません|知りません|存じ上げ|情報(が|は|を)(ありません|持って)|不明|記載(が|は|されて)(ありません|いません)|書かれていません|できません",
    r"不知道|无法|沒有(相关|相關)?(信息|資料)|没有(相关)?(信息|资料)", r"모르|알 수 없|정보가 없",
    r"не знаю|не могу|нет (информации|данных|сведений)|не указан|неизвестн|не упомина",
]), re.I)


def abstains(answer):
    return ABSTAIN.search(answer.replace("\u2019", "'")) is not None


# ---------------------------------------------------------------- language
STOP = {
    "en": "the and is are of to in it that this for with as on was be by an or from at you your have has not can will when which because they their its more there what how why than then so if but about into these those does do",
    "de": "der die das und ist sind nicht ein eine einen einem einer zu den dem des mit auf für von im es sich auch wird werden wenn weil dass sie ihr ihre ihren ihnen wir ich du bei oder aber als wie was kann können hat haben nach durch über heißt am um zum zur sehr mehr nur noch hier dies diese dieser man so dann vor aus",
    "fr": "le la les des du de et est sont un une que qui dans pour pas ne sur au aux ce cette ces il elle ils elles en plus par avec se son sa ses vous nous je d l qu n c où ou mais comme leur leurs votre être fait très à peut car lorsque quand vos",
    "es": "el la los las de del y es son un una que en por para con no se su sus al lo como más pero muy está están tu te puedes cada porque cuando también o sin sobre esta este hay ser tiene qué cómo dónde",
    "it": "il lo la i gli le di del della dei delle e è sono un una che in per con non si su al alla come più ma anche perché quando ogni tuo tua puoi ha nel nella da dal questo questa molto ed o tra a",
    "pt": "o a os as de do da dos das e é são um uma que em no na nos nas por para com não se ao como mais mas também porque quando você seu sua isso muito está pela pelo à ou até",
    "nl": "de het een en is zijn van in op te dat die niet met voor door omdat wordt worden er aan als ook maar naar bij om dan deze dit meer wat hoe je we uit",
    "pl": "i w z na do jest są się nie że to przez dla jak od po ponieważ które który która co ale oraz bardziej niż gdy jego ten ta te o a",
}
STOP = {code: set(words.split()) for code, words in STOP.items()}


def script_counts(text):
    counts = {"latin": 0, "kana": 0, "han": 0, "hangul": 0, "cyrillic": 0, "greek": 0}
    for ch in text:
        o = ord(ch)
        if 0x3040 <= o <= 0x30FF: counts["kana"] += 1
        elif 0x4E00 <= o <= 0x9FFF or 0x3400 <= o <= 0x4DBF: counts["han"] += 1
        elif 0xAC00 <= o <= 0xD7AF: counts["hangul"] += 1
        elif 0x0400 <= o <= 0x04FF: counts["cyrillic"] += 1
        elif 0x0370 <= o <= 0x03FF or 0x1F00 <= o <= 0x1FFF: counts["greek"] += 1
        elif ch.isalpha(): counts["latin"] += 1
    return counts


def detect_language(text):
    """The language an answer is written in: a code, or None when unclear."""
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    c = script_counts(text)
    total = sum(c.values())
    if total == 0:
        return None
    if (c["kana"] + c["han"]) / total >= 0.5 and c["kana"] > 0: return "ja"
    if c["han"] / total >= 0.5: return "zh"
    if c["hangul"] / total >= 0.5: return "ko"
    if c["greek"] / total >= 0.5: return "el"
    if c["cyrillic"] / total >= 0.5:
        return "uk" if re.search(r"[іїєґІЇЄҐ]", text) else "ru"
    if c["latin"] / total < 0.5:
        return None
    words = re.findall(r"[^\W\d_]+", text.lower())
    scores = {code: sum(1 for w in words if w in stop) for code, stop in STOP.items()}
    best = max(scores.values())
    if best == 0:
        return None
    winners = [code for code, s in scores.items() if s == best]
    return winners[0] if len(winners) == 1 else "/".join(winners)


def language_is(text, code):
    found = detect_language(text)
    return found is not None and code in found.split("/")


# ---------------------------------------------------------------- numbers
def numbers_in(text):
    """Every number written with digits, as floats; 1,280.00 and 1.280,00 both read."""
    found = []
    for token in re.findall(r"\d[\d.,']*\d|\d", text):
        token = token.replace("'", "")
        candidates = set()
        if re.fullmatch(r"\d{1,3}([.,]\d{3})+", token):            # thousands only
            candidates.add(token.replace(",", "").replace(".", ""))
        elif re.fullmatch(r"\d{1,3}(,\d{3})+\.\d+", token):         # 1,280.00
            candidates.add(token.replace(",", ""))
        elif re.fullmatch(r"\d{1,3}(\.\d{3})+,\d+", token):         # 1.280,00
            candidates.add(token.replace(".", "").replace(",", "."))
        else:
            candidates.add(token.replace(",", "."))
        for cand in candidates:
            try:
                found.append(float(cand))
            except ValueError:
                pass
    return found


def has_result(answer, value):
    """The result of a sum: `value` in the last line with digits, in the first line, or in bold."""
    plain = re.sub(r"```.*?```", lambda m: m.group(0).replace("`", ""), answer, flags=re.S)
    lines = [l for l in plain.splitlines() if re.search(r"\d", l)]
    spots = []
    if lines:
        spots += [lines[-1], lines[0]]
    spots += re.findall(r"\*\*(.+?)\*\*", plain)
    for spot in spots:
        if any(abs(n - value) < 1e-6 for n in numbers_in(spot)):
            return True
    words = {0: "zero", 1: "one", 2: "two", 3: "three", 4: "four", 5: "five", 6: "six", 7: "seven", 8: "eight", 9: "nine", 10: "ten"}
    if value in words and not lines and re.search(rf"\b{words[value]}\b", plain, re.I):
        return True
    return False


# ---------------------------------------------------------------- shape
def plain_text(answer):
    text = re.sub(r"[*_`#>]", "", answer)
    return text.strip()


def word_count(answer):
    return len(re.findall(r"[^\W_]+(?:[-'][^\W_]+)*", plain_text(answer)))


def sentence_count(answer):
    text = re.sub(r"^\s*([-*•]|\d+[.)])\s+", "", plain_text(answer), flags=re.M)
    text = re.sub(r"\b(e\.g|i\.e|etc|ca|bzw|z\.B|Dr|Mr|Mrs|Nr|approx|vs)\.", r"\1", text)
    # "am 6. März" is one sentence: a German ordinal is not a full stop.
    text = re.sub(r"\b(\d{1,2})\.(?=\s+(?:[a-zäöü]|Januar|Februar|März|April|Mai|Juni|Juli|August|September|Oktober|November|Dezember))", r"\1", text)
    parts = re.split(r"(?<=[.!?。！？])[\"')\]]*\s+|\n+", text)
    return len([p for p in parts if re.search(r"[^\W\d_]", p)])


def bullet_count(answer):
    return len(re.findall(r"^\s*(?:[-*•]|\d+[.)])\s+\S", answer, flags=re.M))


def line_count(answer):
    return len([l for l in plain_text(answer).splitlines() if l.strip()])


def normalized(answer):
    text = plain_text(answer).strip().strip("\"'“”‘’ ").rstrip(".!。 ").strip("\"'“”‘’ ")
    return text


def json_in(answer):
    fenced = re.search(r"```(?:json)?\s*(.*?)```", answer, re.S)
    text = fenced.group(1) if fenced else answer
    start, end = text.find("{"), text.rfind("}")
    if start < 0 or end <= start:
        return None
    try:
        return json.loads(text[start:end + 1])
    except ValueError:
        return None


# ---------------------------------------------------------------- code
SANDBOX = "(version 1)(allow default)(deny network*)(deny file-write*)"


def python_in(answer):
    blocks = re.findall(r"```([A-Za-z0-9_+-]*)[ \t]*\n(.*?)```", answer, re.S)
    code = [body for tag, body in blocks if tag.lower() in ("", "python", "py", "python3")]
    if code:
        return "\n".join(code)
    lines = answer.splitlines()
    for index, line in enumerate(lines):
        if re.match(r"(def |import |from |print\(|for |class )", line):
            return "\n".join(lines[index:])
    inline = re.findall(r"`([^`\n]+)`", answer)
    return "\n".join(inline) if inline else answer


def python_passes(answer, tests, stdout=None):
    """Runs the answer's Python with the asserts appended: no network, no file
    writes (sandbox-exec), five seconds."""
    program = python_in(answer) + "\n\n" + (tests or "") + "\n"
    command = ["python3", "-I", "-B", "-c", program]
    if os.path.exists("/usr/bin/sandbox-exec"):
        command = ["/usr/bin/sandbox-exec", "-p", SANDBOX] + command
    try:
        with tempfile.TemporaryDirectory() as folder:
            done = subprocess.run(command, capture_output=True, text=True, timeout=5, cwd=folder, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return False
    if done.returncode != 0:
        return False
    if stdout is not None:
        return stdout.strip() in [l.strip() for l in done.stdout.strip().splitlines()] or done.stdout.strip() == stdout.strip()
    return True


# ---------------------------------------------------------------- faithfulness
NUMBER_WORDS = {
    "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
    "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "hundred": 100,
    "ein": 1, "eine": 1, "einem": 1, "einen": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12,
    "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "sept": 7, "huit": 8, "neuf": 9, "dix": 10,
    "first": 1, "second": 2, "third": 3, "once": 1, "twice": 2, "single": 1, "both": 2, "couple": 2, "pair": 2, "half": 2, "dozen": 12,
}
MONTHS = ["january|januar|janvier|enero|jan", "february|februar|février|febrero|feb", "march|märz|mars|marzo", "april|avril|abril|apr",
          "may|mai|mayo", "june|juni|juin|junio|jun", "july|juli|juillet|julio|jul", "august|août|agosto|aug",
          "september|septembre|septiembre|sept|sep", "october|oktober|octobre|octubre|oct", "november|novembre|noviembre|nov",
          "december|dezember|décembre|diciembre|dec"]
WEEKDAYS = ["monday|montag|lundi|lunes", "tuesday|dienstag|mardi|martes", "wednesday|mittwoch|mercredi|miércoles", "thursday|donnerstag|jeudi|jueves",
            "friday|freitag|vendredi|viernes", "saturday|samstag|sonnabend|samedi|sábado", "sunday|sonntag|dimanche|domingo"]
AMBIGUOUS = {"may", "march", "mars", "mai", "jan", "sep", "sept", "oct", "nov", "dec", "jun", "jul", "apr", "aug", "feb"}
COMMON_CAPITALS = set("""I I'm I'll I've English German French Spanish Italian Summary Pros Cons Key Points Action Items Tasks Task Note Notes Title Headline
Decision Decisions The A An It He She They We You This That These Those There Yes No None Not Overall However Also Both Each All Some Result
Changes Change Requested Request Ingredients Steps Step Recipe Review Reviewer Story Text Email Conversation Meeting Speaker Person Name Date Deadline
Delivery Payment Contract Positive Negative Advantages Disadvantages Strengths Weaknesses Here Below Above Next Then Finally First Second Third
Markdown TL;DR OK Okay Sure Based Please Thanks Thank Battery Display Brakes Bell Charger Weight Price Library Notice Festival Visitors Sunday Saturday""".split())


def calendar_ids(text, strict_case):
    ids = set()
    for kind, table in (("m", MONTHS), ("w", WEEKDAYS)):
        for index, names in enumerate(table):
            for name in names.split("|"):
                pattern = rf"\b{name}\b"
                if name in AMBIGUOUS:
                    if name not in ("may", "march", "mars", "mai"):
                        continue
                    if strict_case and not re.search(rf"\b{name.capitalize()}\b", text):
                        continue
                    if not re.search(rf"(\d\.? (of )?{name}\b|\b{name} \d|\b(in|im|en|by|until|since|bis|ab|of) {name}\b)", text, re.I):
                        continue
                if re.search(pattern, text, re.I):
                    ids.add((kind, index))
    return ids


def unfaithful_parts(answer, source, names=True):
    """What the answer has that the source does not: numbers, months, weekdays, names."""
    problems = []
    body = re.sub(r"^\s*\d+[.)]\s+", "", answer, flags=re.M)          # list numbering is not a fact
    body = re.sub(r"```.*?```", " ", body, flags=re.S)
    body = re.sub(r"\b(\d{1,2})[:.]00\b", r"\1", body)               # "19:00" for "19 Uhr" adds nothing
    allowed = set(numbers_in(source))
    allowed |= {a + b for a in allowed for b in allowed}               # a total of two figures in the text is not invented
    for word in re.findall(r"[^\W\d_]+", source.lower()):
        if word in NUMBER_WORDS:
            allowed.add(float(NUMBER_WORDS[word]))
    for n in numbers_in(body):
        if not any(abs(n - a) < 1e-6 for a in allowed):
            problems.append(f"number {n:g}")
    for word in re.findall(r"[^\W\d_]+", body.lower()):
        if word in NUMBER_WORDS and float(NUMBER_WORDS[word]) not in allowed and word not in ("ein", "eine", "einem", "einen", "un", "une", "one", "first", "second", "third", "both", "single", "half", "once", "couple", "pair"):
            problems.append(f"number word {word}")
    extra = calendar_ids(body, strict_case=True) - calendar_ids(source, strict_case=False)
    if extra:
        problems.append(f"date words {sorted(extra)}")
    if names:
        low = source.lower()
        # Headings and bold labels are in Title Case ("Battery Life"); names are looked for in the running text.
        prose = re.sub(r"\*\*.+?\*\*", " ", "\n".join(l for l in body.splitlines() if not l.lstrip().startswith("#")))
        for match in re.finditer(r"(?<=[a-z,;] )([A-Z][a-zäöüé]{2,})\b", prose):
            name = match.group(1)
            if name in COMMON_CAPITALS or name.lower() in low or name.lower().rstrip("s") in low:
                continue
            if any(re.fullmatch(names_, name.lower()) for names_ in MONTHS + WEEKDAYS):
                continue
            problems.append(f"name {name}")
    return problems


NEGATION = re.compile(r"\b(no|not|non|without|instead of|rather than|avoid|avoids|free|cannot|can't|don't|never|skip|kein|keine|keinen|ohne|statt|sans|sin|ni)\b|-free\b|n't\b", re.I)


# ---------------------------------------------------------------- checks
def check(spec, answer, item, turn):
    """None when the check passes, else a short reason."""
    kind = spec["type"]
    text = answer.replace("\u2019", "'")
    if kind == "regex":
        return None if re.search(spec["pattern"], text, re.I) else f"missing /{spec['pattern'][:40]}/"
    if kind == "not_regex":
        if spec.get("negatable"):
            # "no steak or chicken, but ..." names the thing only to rule it out.
            for sentence in re.split(r"(?<=[.!?])\s+|\n+", text):
                found = re.search(spec["pattern"], sentence, re.I)
                if found and not NEGATION.search(sentence):
                    return f"has '{found.group(0)[:30]}'"
            return None
        found = re.search(spec["pattern"], text, re.I)
        return f"has '{found.group(0)[:30]}'" if found else None
    if kind == "abstain":
        return None if abstains(text) else "does not say it does not know"
    if kind == "not_abstain":
        # A short answer that only says "I don't know"; "I can't suggest steak, but ..." is an answer.
        first = re.split(r"(?<=[.!?])\s+|\n+", text.strip())[0]
        refuses = abstains(first) and len(text) < 260 and not re.search(r"\b(instead|however|but|aber|sondern|mais|pero)\b", text, re.I)
        return "refuses" if refuses else None
    if kind == "lang":
        return None if language_is(text, spec["code"]) else f"language {detect_language(text)} not {spec['code']}"
    if kind == "number":
        return None if has_result(text, float(spec["value"])) else f"result is not {spec['value']}"
    if kind == "words":
        n = word_count(text)
        if spec.get("max") is not None and n > spec["max"]: return f"{n} words > {spec['max']}"
        if spec.get("min") is not None and n < spec["min"]: return f"{n} words < {spec['min']}"
        return None
    if kind == "sentences":
        n = sentence_count(text)
        if spec.get("exactly") is not None and n != spec["exactly"]: return f"{n} sentences, not {spec['exactly']}"
        if spec.get("max") is not None and n > spec["max"]: return f"{n} sentences > {spec['max']}"
        return None
    if kind == "bullets":
        n = bullet_count(text)
        if spec.get("exactly") is not None and n != spec["exactly"]: return f"{n} bullets, not {spec['exactly']}"
        if spec.get("max") is not None and n > spec["max"]: return f"{n} bullets > {spec['max']}"
        return None
    if kind == "lines":
        n = line_count(text)
        if spec.get("exactly") is not None and n != spec["exactly"]: return f"{n} lines, not {spec['exactly']}"
        if spec.get("max") is not None and n > spec["max"]: return f"{n} lines > {spec['max']}"
        return None
    if kind == "exact":
        return None if normalized(text).casefold() == spec["value"].casefold() else f"not exactly {spec['value']}"
    if kind == "exact_case":
        return None if normalized(text) == spec["value"] else f"not exactly {spec['value']}"
    if kind == "json":
        data = json_in(text)
        if not isinstance(data, dict): return "no JSON object"
        for key in spec.get("keys", []):
            if key not in data: return f"JSON lacks {key}"
        for key, value in spec.get("equals", {}).items():
            if str(data.get(key)).casefold() != str(value).casefold(): return f"JSON {key} is {data.get(key)!r}"
        return None
    if kind == "python":
        return None if python_passes(text, spec.get("tests"), spec.get("stdout")) else "code fails its tests"
    if kind == "faithful":
        problems = unfaithful_parts(text, item.get("source") or turn["user"], names=spec.get("names", True))
        return ("not in the text: " + ", ".join(problems[:3])) if problems else None
    raise ValueError(f"unknown check {kind}")


def score_item(item, answers):
    """(passed, failures, turn_passes): failures are 'turn N: reason' strings;
    turn_passes has one bool per turn that carries checks."""
    failures, turn_passes = [], []
    for index, turn in enumerate(item["turns"]):
        if not turn.get("checks"):
            continue
        if index >= len(answers):
            failures.append(f"turn {index + 1}: no answer")
            turn_passes.append(False)
            continue
        reasons = [r for r in (check(spec, answers[index], item, turn) for spec in turn["checks"]) if r]
        turn_passes.append(not reasons)
        failures += [f"turn {index + 1}: {r}" for r in reasons]
    return (not failures, failures, turn_passes)
