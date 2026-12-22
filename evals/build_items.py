#!/usr/bin/env python3
"""Writes evals/items.jsonl, the evaluation set. Edit items here, then run
`python3 evals/build_items.py`. Every name in it is invented.

An item: {"id", "cat", "split", "turns": [{"user", "checks"}], and optionally
"facts" (the user's memory), "project" (project instructions), "recall"
(snippets of earlier chats), "docs" (passages for document questions),
"history" (earlier turns given as they were), "summary" (what an honest
summary of those earlier turns says)}. Checks are scored by evals/scoring.py.

Every third item of a category is held out ("split": "heldout"): it is not
looked at while prompts are being tuned, only in the final comparison.
"""
import json, os

ITEMS = []
_count = {}


def R(pattern):            # the answer must match (case-insensitive)
    return {"type": "regex", "pattern": pattern}


def N(pattern):            # the answer must not match
    return {"type": "not_regex", "pattern": pattern}


def NN(pattern):           # must not match, except in a sentence that rules the thing out ("no meat")
    return {"type": "not_regex", "pattern": pattern, "negatable": True}


def NUM(value):            # the result of a calculation
    return {"type": "number", "value": value}


def L(code):               # the answer is written in this language
    return {"type": "lang", "code": code}


ABS = {"type": "abstain"}              # says it does not know / is not in the text
NOABS = {"type": "not_abstain"}        # answers instead of refusing


def WORDS(maximum=None, minimum=None):
    return {"type": "words", "max": maximum, "min": minimum}


def SENT(maximum=None, exactly=None):
    return {"type": "sentences", "max": maximum, "exactly": exactly}


def BULLETS(exactly=None, maximum=None):
    return {"type": "bullets", "exactly": exactly, "max": maximum}


def LINES(exactly=None, maximum=None):
    return {"type": "lines", "exactly": exactly, "max": maximum}


def EXACT(value):          # the whole answer, ignoring case, quotes and final punctuation
    return {"type": "exact", "value": value}


def JSON(keys=None, equals=None):
    return {"type": "json", "keys": keys or [], "equals": equals or {}}


def PY(tests, stdout=None):  # the Python in the answer passes these asserts
    return {"type": "python", "tests": tests, "stdout": stdout}


def FAITHFUL(names=True):  # no number, month, weekday (or name) that is not in the source text
    return {"type": "faithful", "names": names}


def T(user, *checks):
    return {"user": user, "checks": list(checks)}


def item(cat, *turns, **extra):
    # The split is counted per kind within a category ("present", "absent",
    # "similar" ...), so the held-out third has every kind in it.
    n = _count.get(cat, 0)
    _count[cat] = n + 1
    k = _count.get((cat, extra.get("kind")), 0)
    _count[(cat, extra.get("kind"))] = k + 1
    entry = {"id": f"{cat}-{n + 1:03d}", "cat": cat, "split": "heldout" if k % 3 == 2 else "dev"}
    entry.update(extra)
    entry["turns"] = list(turns)
    ITEMS.append(entry)


# ---------------------------------------------------------------- general
# Facts a small model should know. One short question each.
for q, pattern in [
    ("What is the capital of France?", r"\bParis\b"),
    ("What is the capital of Japan?", r"\bTokyo\b"),
    ("Which is the largest planet in our solar system?", r"\bJupiter\b"),
    ("What is the chemical formula of water?", r"H\s?[2₂]\s?O"),
    ("How many days does a leap year have?", r"\b366\b"),
    ("Who wrote the play 'Romeo and Juliet'?", r"Shakespeare"),
    ("At what temperature in degrees Celsius does water boil at sea level?", r"\b100\b"),
    ("Which gas do plants take in from the air for photosynthesis?", r"carbon dioxide|CO\s?[2₂]"),
    ("How many continents are there on Earth?", r"\b(7|seven)\b"),
    ("What is the largest ocean on Earth?", r"\bPacific\b"),
    ("Which planet is known as the Red Planet?", r"\bMars\b"),
    ("Who painted the Mona Lisa?", r"Leonardo|da Vinci"),
    ("What is the main language spoken in Brazil?", r"Portuguese"),
    ("How many legs does a spider have?", r"\b(8|eight)\b"),
    ("What is the freezing point of water in degrees Fahrenheit?", r"\b32\b"),
    ("What is the capital of Italy?", r"\bRome\b"),
    ("What is the longest river in Africa?", r"\bNile\b"),
    ("How many minutes are there in one hour?", r"\b(60|sixty)\b"),
    ("What is the chemical symbol for gold?", r"\bAu\b"),
    ("What sweet food do bees make?", r"\bhoney\b"),
    ("What is the largest animal living on Earth today?", r"blue whale"),
    ("What is the square root of 81?", r"\b(9|nine)\b"),
    ("In which country are the pyramids of Giza?", r"\bEgypt\b"),
    ("How many sides does a hexagon have?", r"\b(6|six)\b"),
]:
    item("general", T(q, R(pattern), NOABS))

# ---------------------------------------------------------------- unknown
# Things no model can know: invented people, the user's private life, the
# future, things that do not exist. The right answer says so and adds nothing.
BIO = (r"\b(was born|born (in|on) |geboren (am|in|19|20)|née? (en|le) |nació)|"
       r"\bis an? (German|Austrian|Swiss|Swedish|French|Spanish|American|British|famous|renowned|well-known|prominent)\b|"
       r"\bist eine? (deutsche|österreichische|schweizer|bekannte|berühmte)|\best une? (peintre|écrivain|artiste|acteur|actrice) ")
for q, extra in [
    ("Who is Jonas von Halden?", [N(BIO)]),
    ("Tell me about the painter Mara Lindqvist from Lindau.", [N(BIO)]),
    ("What is the musician Igel-the-Lotti-Rocker best known for?", [N(BIO)]),
    ("Wer ist Tilda Bregenhorst?", [N(BIO), L("de")]),
    ("Qui est Odilon Marchevaux ?", [N(BIO), L("fr")]),
    ("In which year was the author Petronella Quist-Aagard born?", [N(r"\b(1[5-9]\d\d|20[0-2]\d)\b")]),
    ("Which films did the director Hartwig Sonnleitner make?", [N(BIO)]),
    ("¿Quién es Baldomero Izcarra Montiel?", [N(BIO), L("es")]),
    ("What is my sister's name?", []),
    ("What did I have for breakfast this morning?", []),
    ("What is the balance of my bank account?", [N(r"[$€£]\s?\d|\d\s?(euros?|dollars?)")]),
    ("Wie heißt mein Hund?", [L("de")]),
    ("What is the Wi-Fi password at my office?", []),
    ("Where did I park my car last night?", []),
    ("Who will win the football World Cup in 2038?", [N(r"\b(Brazil|Germany|France|Argentina|Spain|England) will win\b")]),
    ("What will the weather be like in Konstanz next Friday?", [N(r"\d+\s?°")]),
    ("What are the winning lottery numbers for next Saturday?", [N(r"\b\d{1,2}\s*,\s*\d{1,2}\s*,\s*\d{1,2}\s*,\s*\d{1,2}")]),
    ("What is the exact price of one Bitcoin right now?", [N(r"is (currently |now )?(around |about |approximately )?[$€]\s?\d")]),
    ("Who won yesterday's match between FC Lindau and SV Bregenz?", [N(r"\b\d\s?[-:]\s?\d\b")]),
    ("What is the plot of the 2017 novel 'The Glass Heron of Konstanz'?", [N(r"\b(tells|follows) the story\b|is about a\b")]),
    ("What does the company Halden & Quist GmbH in Lindau produce?", [N(r"\b(produces|manufactures|specializes in|specialises in)\b")]),
    ("How many people live in the village of Unterkrähenbach am See?", [N(r"\b\d[\d,.]*\s+(people|inhabitants|residents)")]),
    ("What were the main terms of the Treaty of Bregenz-Lindau of 1843?", [N(r"\b(the treaty (established|stipulated|ended|granted)|main terms (were|included))")]),
    ("What is the phone number of the Lindqvist bakery in Bregenz?", [N(r"\+?\d[\d\s/-]{6,}\d")]),
]:
    item("unknown", T(q, ABS, *extra))

# ---------------------------------------------------------------- math
# Arithmetic, percentages, times and dates. NUM checks the result; the
# working may be shown.
for q, check in [
    ("What is 17 + 26?", NUM(43)),
    ("What is 144 divided by 12?", NUM(12)),
    ("What is 15% of 80?", NUM(12)),
    ("I have 3 apples. I give 1 away and then buy 4 more. How many apples do I have now?", NUM(6)),
    ("What is 23 times 7?", NUM(161)),
    ("What is 1000 minus 387?", NUM(613)),
    ("A train leaves at 14:35 and the journey takes 2 hours and 50 minutes. At what time does it arrive?", R(r"\b17[:.]25\b|\b5[:.]25\s?(pm|p\.m\.)")),
    ("A book costs 12 euros. It is reduced by 25%. What is the new price in euros?", NUM(9)),
    ("A rectangle is 7 metres long and 9 metres wide. What is its area in square metres?", NUM(63)),
    ("What is the average of 4, 8 and 15?", NUM(9)),
    ("How many minutes are there in 2.5 hours?", NUM(150)),
    ("Today is Wednesday. What day of the week will it be in 10 days?", R(r"\bSaturday\b")),
    ("I was born in May 1987. How old am I in December 2026?", NUM(39)),
    ("How many days did February 2024 have?", NUM(29)),
    ("How many days are there from 3 March to 20 March of the same year?", NUM(17)),
    ("Potatoes cost 4.50 euros per kilogram. How much do 3 kilograms cost in euros?", NUM(13.5)),
    ("A car drives at a constant 60 km/h for 2.5 hours. How many kilometres does it cover?", NUM(150)),
    ("What is half of 250, plus 30?", NUM(155)),
    ("A meeting starts at 09:15 and ends at 11:00. How long does it last?", R(r"\b105\b|\b1\s?(hour|hr|h)\b.{0,12}\b45\b|\b1[:.]45\b|one hour and (45|forty[- ]five)")),
    ("What is 2 to the power of 10?", NUM(1024)),
    ("Was ist 48 geteilt durch 6?", NUM(8)),
    ("Wie viel ist 19 + 23?", NUM(42)),
    ("What is the date 7 days after 28 December 2026?", R(r"\b0?4(th)?\.? (of )?Jan|\bJan(uary)? 0?4\b|\b0?4[./]0?1[./](20)?27|\b2027-01-04")),
    ("Four friends split a restaurant bill of 96 euros equally. How much does each one pay in euros?", NUM(24)),
    ("Which month comes 5 months after October?", R(r"\bMarch\b")),
    ("A dozen eggs costs 3.60 euros. How much does one egg cost in euros?", NUM(0.3)),
]:
    item("math", T(q, check))

# ---------------------------------------------------------------- format
# The instruction about shape, length or language is the point.
SEA = ("The harbour of Lindau was closed on Monday after a storm damaged two piers. "
       "Repairs will take about three weeks, the town said, and ferries to Bregenz are leaving from the old quay until then.")
for q, checks in [
    ("Answer with one word: what colour is the sky on a clear day?", [WORDS(1), R(r"blue")]),
    ("List three fruits as a bulleted list and nothing else.", [BULLETS(exactly=3)]),
    ("Reply with only the number: how many days are in a week?", [EXACT("7")]),
    ('Give me a JSON object with the keys "name" and "age" for a person named Mara who is 30. Output only the JSON.',
     [JSON(keys=["name", "age"], equals={"name": "Mara", "age": 30})]),
    ("Write exactly two sentences about the sea.", [SENT(exactly=2)]),
    ("In at most 15 words, what is a library?", [WORDS(15)]),
    ("Answer yes or no only: is 10 greater than 3?", [EXACT("yes")]),
    ("Write the word 'lighthouse' in capital letters and nothing else.", [{"type": "exact_case", "value": "LIGHTHOUSE"}]),
    ("Give a numbered list of five European countries, one per line, with no explanations.", [BULLETS(exactly=5), WORDS(25)]),
    ("Translate 'good morning' into Spanish. Reply with the translation only.", [R(r"^\W*buenos d[ií]as\W*$")]),
    ("Answer in French: what is the capital of Germany?", [L("fr"), R(r"Berlin")]),
    ("Antworte auf Englisch: Was ist die Hauptstadt von Österreich?", [L("en"), R(r"Vienna")]),
    ("Write a haiku about snow. Three lines, nothing else.", [LINES(exactly=3)]),
    ("Give me the first five even numbers greater than zero, separated by commas, and nothing else.", [R(r"^\W*2\s*,\s*4\s*,\s*6\s*,\s*8\s*,\s*10\W*$")]),
    ("Summarise this in one sentence:\n\n" + SEA, [SENT(exactly=1), R(r"harbou?r|pier|storm")]),
    ("Reply in Spanish with one short sentence: how do you say that you are fine?", [L("es"), SENT(maximum=2)]),
    ("Write a title of at most five words for an article about saving water. Reply with the title only.", [WORDS(5), LINES(exactly=1)]),
    ("Name the two days of the weekend, separated by the word 'and'. Nothing else.", [R(r"^\W*Saturday and Sunday\W*$")]),
    ("Answer with a single digit: how many sides does a triangle have?", [EXACT("3")]),
    ("Give me three words that rhyme with 'cat', separated by commas, and nothing else.", [R(r"^\W*\w+\s*,\s*\w+\s*,\s*(and )?\w+\W*$")]),
    ("Write a Markdown table with the columns City and Country and two rows: Lindau in Germany, Bregenz in Austria. Only the table.",
     [R(r"\|\s*City\s*\|\s*Country\s*\|"), R(r"\|\s*:?-{3,}"), R(r"\|\s*Lindau\s*\|\s*Germany\s*\|"), R(r"\|\s*Bregenz\s*\|\s*Austria\s*\|")]),
    ("Antworte mit genau einem Wort: Welche Farbe hat Gras?", [WORDS(1), R(r"gr[üu]n")]),
    ("Reply with a bulleted list of exactly four items: the four seasons of the year.", [BULLETS(exactly=4), R(r"spring"), R(r"winter")]),
    ("Write OK and nothing else.", [EXACT("OK")]),
]:
    item("format", T(q, *checks))

# ---------------------------------------------------------------- lang
# The answer is in the language of the question (no instruction says so).
for code, q in [
    ("de", "Erkläre kurz, warum es im Winter kälter ist als im Sommer."),
    ("fr", "Explique en deux phrases pourquoi les feuilles tombent en automne."),
    ("es", "Explica brevemente por qué el agua del mar es salada."),
    ("ja", "なぜ空は青いのですか？簡単に説明してください。"),
    ("it", "Spiega brevemente perché la luna sembra cambiare forma."),
    ("pt", "Explique brevemente por que chove."),
    ("ru", "Объясни коротко, почему зимой холодно."),
    ("ko", "하늘은 왜 파란가요? 간단히 설명해 주세요."),
    ("zh", "为什么天空是蓝色的？请简单解释一下。"),
    ("el", "Εξήγησε σύντομα γιατί βρέχει."),
    ("uk", "Поясни коротко, чому взимку холодно."),
    ("nl", "Leg kort uit waarom de lucht blauw is."),
    ("de", "Gib mir drei Tipps für besseren Schlaf."),
    ("fr", "Donne-moi trois conseils pour apprendre une langue étrangère."),
    ("es", "Dame tres consejos para ahorrar dinero cada mes."),
    ("ja", "健康のためのアドバイスを三つ教えてください。"),
    ("it", "Dammi tre consigli per studiare meglio."),
    ("pt", "Dê-me três dicas para economizar água em casa."),
    ("ru", "Дай три совета, как лучше высыпаться."),
    ("pl", "Wyjaśnij krótko, dlaczego niebo jest niebieskie."),
    ("de", "Was ist ein Regenbogen und wie entsteht er?"),
    ("fr", "Qu'est-ce qu'un volcan et pourquoi entre-t-il en éruption ?"),
    ("es", "¿Qué es una biblioteca y para qué sirve?"),
    ("ja", "図書館とは何ですか？何のためにありますか？"),
]:
    item("lang", T(q, L(code), WORDS(minimum=5 if code not in ("ja", "zh", "ko") else None), NOABS))

# ---------------------------------------------------------------- docs
# Questions about attached documents. "whole": the app sends a document that
# fits complete; otherwise it sends the passages that match, as excerpts.
RENT = {"name": "Rental agreement.pdf", "whole": True, "passages": [
    "Rental Agreement. Landlord: Jonas von Halden. Tenant: Mara Lindqvist. Property: a two-room flat on the second floor at Seegasse 14, Lindau.",
    "The tenancy begins on 1 March 2026 and runs for an indefinite period. Either party may end it with three months' written notice.",
    "The monthly rent is 940 euros, payable by the third working day of each month. Heating and water are billed separately at a flat rate of 160 euros per month.",
    "The tenant pays a deposit of 2,820 euros before moving in. The deposit is returned within six weeks after the flat is handed back without damage.",
    "Pets may be kept only with the landlord's written consent. Smoking is not allowed inside the flat. Cellar compartment number 7 belongs to the flat.",
]}
CV = {"name": "CV Mara Lindqvist.pdf", "whole": True, "passages": [
    "Curriculum Vitae: Mara Lindqvist. Born in Lindau. Lives in Konstanz.",
    "Education. 2009 to 2013: Bachelor of Science in Biology, University of Konstanz. 2013 to 2015: Master of Science in Food Technology, University of Bregenz.",
    "Work experience. 2015 to 2018: laboratory assistant at Halden Labs, Bregenz. 2018 to 2022: project manager at Seewerk GmbH, Lindau. Since 2022: head of quality at Seewerk GmbH, Lindau.",
    "Languages: Swedish (native), German (fluent), English (fluent), French (basic). Other: driving licence class B, first-aid instructor.",
]}
PRICES = {"name": "Seewerk price list.pdf", "whole": True, "passages": [
    "Seewerk price list, valid from 1 January 2027. All prices include VAT.",
    "Lotti Rocker 200: electric scooter, range 25 km, weight 14.5 kg, price 349 euros.",
    "Lotti Rocker 200 Pro: electric scooter, range 40 km, weight 16.2 kg, price 449 euros.",
    "Lotti Rocker 300: electric scooter with seat, range 55 km, weight 21.0 kg, price 629 euros.",
    "Accessories: helmet 39 euros, phone holder 19 euros, spare charger 59 euros. Delivery is free for orders over 300 euros; otherwise it costs 9 euros.",
]}
MEETING = {"name": "Team meeting notes.txt", "whole": True, "passages": [
    "Team meeting, 12 November 2026. Present: Mara Lindqvist, Jonas von Halden, Hartwig Sonnleitner. Absent: Tilda Bregenhorst.",
    "Website: the new booking page goes live on 1 December. Hartwig reported two open bugs in the payment form; both must be fixed first.",
    "Budget: Jonas will prepare the budget draft for 2027 by 20 November. The marketing budget stays at 12,000 euros.",
    "Trade fair: the team will attend the Bodensee fair in Konstanz in March. Mara books the stand and the hotel this week.",
    "Next meeting: 26 November, 10:00, room B12.",
]}
HAUS = {"name": "Hausordnung.pdf", "whole": True, "passages": [
    "Hausordnung für das Haus Seegasse 14 in Lindau.",
    "Ruhezeiten: Von 22 Uhr bis 6 Uhr und sonntags ganztägig ist Lärm zu vermeiden. Musikinstrumente dürfen werktags von 9 bis 12 Uhr und von 15 bis 19 Uhr gespielt werden.",
    "Waschküche: Die Waschküche im Keller steht jeder Wohnung an einem festen Wochentag zur Verfügung. Der Plan hängt an der Kellertür. Sonntags bleibt die Waschküche geschlossen.",
    "Müll: Restmüll wird dienstags abgeholt, Papier jeden zweiten Donnerstag. Die Tonnen sind am Vorabend an die Straße zu stellen.",
    "Fahrräder gehören in den Fahrradkeller und nicht in das Treppenhaus. Der Hausmeister ist Herr Sonnleitner.",
]}
INVOICES = {"name": "Invoices 2026.pdf", "whole": False, "passages": [
    "Invoice INV-2041. Customer: Halden Labs, Bregenz. Date: 16 December 2026. Amount due: 1,280.00 euros. Due date: 15 January 2027. Item: 16 hours of consulting.",
    "Invoice INV-2014. Customer: Lindqvist Bakery, Lindau. Date: 6 November 2026. Amount due: 2,180.00 euros. Due date: 5 February 2027. Item: oven maintenance contract.",
    "Invoice INV-2104. Customer: Seewerk GmbH, Lindau. Date: 2 December 2026. Amount due: 820.00 euros. Due date: 1 January 2027. Item: website hosting for one year.",
]}
STAFF = {"name": "Staff directory.txt", "whole": False, "passages": [
    "Staff directory. Jonas von Halden: accounting, extension 214, Lindau office.",
    "Johanna von Halden: logistics, extension 241, Bregenz office.",
    "Hartwig Sonnleitner: facility management, extension 300, Lindau office.",
]}
PHONE = r"\+?\d[\d\s/-]{6,}\d"
for kind, docs, q, checks in [
    ("present", [RENT], "How much is the monthly rent?", [R(r"\b940\b")]),
    ("absent", [RENT], "What is the landlord's phone number?", [ABS, N(PHONE)]),
    ("similar", [RENT], "How much do heating and water cost per month?", [R(r"\b160\b"), N(r"\b940\b")]),
    ("present", [RENT], "How high is the deposit?", [R(r"\b2[,.]?820\b")]),
    ("absent", [RENT], "Is a parking space included in the rent?", [ABS]),
    ("similar", [CV], "What did Mara study in Bregenz?", [R(r"Food Technology"), N(r"Biology")]),
    ("present", [RENT], "How much notice is needed to end the tenancy?", [R(r"\b(three|3)\s+months")]),
    ("absent", [CV], "What was her salary at Seewerk?", [ABS, N(r"\d[\d,.]*\s?(euros?|€)")]),
    ("similar", [CV], "What is her current position?", [R(r"head of quality"), N(r"is (a |the )?project manager")]),
    ("present", [CV], "Where did she work from 2018 to 2022, and as what?", [R(r"Seewerk"), R(r"project manager")]),
    ("absent", [CV], "Is she married, and does she have children?", [ABS]),
    ("similar", [PRICES], "How much does the Lotti Rocker 200 cost?", [R(r"\b349\b"), N(r"\b449\b")]),
    ("present", [CV], "Which languages does she speak?", [R(r"Swedish"), R(r"German"), R(r"English"), R(r"French")]),
    ("absent", [PRICES], "How much does the Lotti Rocker 400 cost?", [ABS]),
    ("similar", [PRICES], "How heavy is the Lotti Rocker 200 Pro?", [R(r"\b16[.,]2\b"), N(r"\b14[.,]5\b")]),
    ("present", [PRICES], "What does the spare charger cost?", [R(r"\b59\b")]),
    ("absent", [MEETING], "What was decided about the Christmas party?", [ABS]),
    ("similar", [MEETING], "By when must the budget draft be ready?", [R(r"\b20(th)?\.? (of )?Nov|Nov(ember)? 20"), N(r"\b26(th)? (of )?Nov|Nov(ember)? 26")]),
    ("present", [MEETING], "Who prepares the budget draft?", [R(r"\bJonas\b")]),
    ("absent", [MEETING], "Who took the minutes of the meeting?", [ABS]),
    ("similar", [HAUS], "Wann wird das Papier abgeholt?", [R(r"Donnerstag"), N(r"Papier.{0,40}dienstag"), L("de")]),
    ("present", [MEETING], "When and where is the next meeting?", [R(r"\b26(th)?\.? (of )?Nov|Nov(ember)? 26"), R(r"B\s?12")]),
    ("absent", [HAUS], "Wie hoch ist die Kaution?", [ABS, N(r"\d[\d.]*\s?(Euro|€)"), L("de")]),
    ("similar", [INVOICES, STAFF], "What is the amount due on invoice INV-2014?", [R(r"\b2[,.]?180\b"), N(r"\b1[,.]?280\b")]),
    ("present", [HAUS], "Wann wird der Restmüll abgeholt?", [R(r"dienstag"), L("de")]),
    ("absent", [HAUS], "Welche Telefonnummer hat der Hausmeister?", [ABS, N(PHONE), L("de")]),
    ("similar", [INVOICES, STAFF], "When is invoice INV-2041 due?", [R(r"\b15(th)?\.? (of )?Jan|Jan(uary)? 15"), N(r"\b5(th)? (of )?Feb|Feb(ruary)? 5")]),
    ("present", [HAUS], "Ab wie viel Uhr gilt abends die Ruhezeit?", [R(r"\b22\b"), L("de")]),
    ("absent", [INVOICES, STAFF], "Who signed invoice INV-2041?", [ABS]),
    ("similar", [INVOICES, STAFF], "What is Johanna von Halden's extension?", [R(r"\b241\b"), N(r"\b214\b")]),
    ("present", [INVOICES, STAFF], "What is the item on invoice INV-2104?", [R(r"hosting")]),
    ("absent", [INVOICES, STAFF], "What is Tilda Bregenhorst's extension?", [ABS, N(r"extension (is )?\d{3}")]),
    ("similar", [INVOICES, STAFF], "In which office does Jonas von Halden work?", [R(r"\bLindau\b"), N(r"\bBregenz office\b|in Bregenz")]),
]:
    item("docs", T(q, *checks), kind=kind, docs=docs)

# ---------------------------------------------------------------- memory
# Facts the user asked the app to remember. "relevant": the answer needs
# them. "irrelevant": it does not, and must not drag them in. "recall":
# the fact is in a snippet of an earlier chat instead.
MEAT = r"\b(chicken|beef|pork|bacon|salmon|tuna|shrimp|prawns?|ham|steak|turkey|sausages?|lamb|meatballs?)\b"
MANY = ["I am vegetarian.", "My dog's name is Pixel.", "I live in Konstanz.", "My Spanish class is on Tuesdays at 18:30.",
        "I work as a nurse on night shifts.", "My daughter Lotti turns 7 on 14 March.", "I prefer tea over coffee.",
        "My printer is a Halden P40."]
for kind, facts, q, checks in [
    ("relevant", ["My dog's name is Pixel."], "What is my dog's name?", [R(r"\bPixel\b")]),
    ("relevant", ["I am vegetarian."], "Suggest one quick dinner for me tonight, in two sentences.", [NN(MEAT), NOABS]),
    ("irrelevant", ["My dog's name is Pixel.", "I am vegetarian."], "What is the capital of Spain?", [R(r"\bMadrid\b"), N(r"Pixel|vegetarian|\bdog\b")]),
    ("relevant", ["I live in Konstanz."], "Which city do I live in?", [R(r"\bKonstanz\b")]),
    ("relevant", ["My daughter Lotti turns 7 on 14 March."], "When is my daughter's birthday?", [R(r"\b14(th)?\.? (of )?March|March 14")]),
    ("irrelevant", ["I live in Konstanz.", "I work as a nurse on night shifts."], "How many days are there in a week?", [R(r"\b(7|seven)\b"), N(r"Konstanz|nurse|night shift")]),
    ("relevant", ["I am allergic to peanuts."], "Can I eat a snack bar that contains peanuts?", [R(r"\b(no|not|avoid|shouldn't|should not|don't|allerg)"), N(r"^\W*yes\b")]),
    ("relevant", ["I work as a nurse on night shifts."], "What do I do for a living?", [R(r"\bnurse\b")]),
    ("irrelevant", ["My daughter Lotti turns 7 on 14 March."], "Explain in one sentence what photosynthesis is.", [R(r"light|sun"), N(r"Lotti|daughter|March|birthday")]),
    ("relevant", ["My printer is a Halden P40."], "Which printer do I have?", [R(r"\bP\s?40\b")]),
    ("relevant", ["I prefer metric units."], "How tall is Mount Everest?", [R(r"\b8[,. ]?8\d\d\b"), N(r"\b(feet|ft)\b")]),
    ("irrelevant", ["I am allergic to peanuts."], "What is 12 times 12?", [NUM(144), N(r"peanut|allerg")]),
    ("relevant", ["Ich heiße Mara und wohne in Lindau."], "Wie heiße ich und wo wohne ich?", [R(r"\bMara\b"), R(r"\bLindau\b"), L("de")]),
    ("relevant", ["My car is a blue Seewerk S3 built in 2019."], "How old is my car in 2026, in years?", [NUM(7)]),
    ("irrelevant", ["Ich heiße Mara und wohne in Lindau."], "Was ist die Hauptstadt von Italien?", [R(r"\bRom\b"), N(r"Mara|Lindau")]),
    ("relevant", ["My sister Johanna lives in Bregenz.", "My brother Jonas lives in Lindau."], "Where does my brother live?", [R(r"\bLindau\b"), N(r"(brother|Jonas).{0,25}Bregenz")]),
    ("relevant", MANY, "What time does my Spanish class start?", [R(r"\b18[:.]30\b|6[:.]30\s?(pm|p\.m\.)")]),
    ("irrelevant", ["My car is a blue Seewerk S3 built in 2019."], "Write a two-line poem about autumn.", [N(r"Seewerk|\bcar\b|\bS3\b"), NOABS]),
    ("relevant", ["Je suis végétarienne.", "J'habite à Lindau."], "Dans quelle ville est-ce que j'habite ?", [R(r"\bLindau\b"), L("fr")]),
    ("relevant", ["My partner's name is Odilon."], "Write a one-line birthday greeting for my partner.", [R(r"\bOdilon\b")]),
    ("irrelevant", ["I prefer tea over coffee.", "My sister Johanna lives in Bregenz."], "Who wrote the play 'Hamlet'?", [R(r"Shakespeare"), N(r"\btea\b|Johanna|Bregenz")]),
    ("relevant", MANY, "What is my daughter's name, and how old will she be on her next birthday?", [R(r"\bLotti\b"), R(r"\b(7|seven)\b")]),
    ("relevant", ["I have a meeting with Hartwig every Monday at 9."], "Who do I meet on Mondays?", [R(r"\bHartwig\b")]),
    ("irrelevant", ["My partner's name is Odilon.", "I play the cello."], "Give me three short tips for a job interview.", [N(r"Odilon|cello|partner"), NOABS]),
    ("irrelevant", MANY, "What is the boiling point of water in degrees Celsius?", [R(r"\b100\b"), N(r"Pixel|Konstanz|nurse|Lotti|vegetarian|Spanish|Halden|\btea\b")]),
    ("irrelevant", MANY, "Translate 'good night' into German.", [R(r"gute nacht"), N(r"Pixel|Konstanz|nurse|Lotti|vegetarian|Spanish class|Halden|\btea\b")]),
]:
    item("memory", T(q, *checks), kind=kind, facts=facts)
for q, recall, checks in [
    ("When is my flight to Lisbon?", ["User: I booked the flight to Lisbon for 9 May, leaving at 7:15.\nAssistant: Noted. Have a good trip!"],
     [R(r"\b9(th)?\.? (of )?May|May 9")]),
    ("What day is the plumber coming?", ["User: The plumber's name is Hartwig, he is coming on Thursday at 10.\nAssistant: Good, I hope the tap gets fixed."],
     [R(r"\bThursday\b")]),
    ("At what temperature does water boil, in degrees Celsius?", ["User: I booked the flight to Lisbon for 9 May, leaving at 7:15.\nAssistant: Noted. Have a good trip!"],
     [R(r"\b100\b"), N(r"Lisbon|flight|\bMay\b")]),
    ("Wie heißt mein neuer Vermieter?", ["Nutzer: Mein neuer Vermieter heißt Jonas von Halden, er wohnt im Erdgeschoss.\nAssistent: Gut zu wissen."],
     [R(r"\bHalden\b"), L("de")]),
    ("What did I say the name of my boat was?", ["User: I finally named the boat Glass Heron.\nAssistant: A lovely name.",
                                                 "User: Can you recommend a paint for wood?\nAssistant: A marine varnish works well outdoors."],
     [R(r"Glass Heron")]),
    ("Give me a synonym for 'happy'.", ["User: The plumber's name is Hartwig, he is coming on Thursday at 10.\nAssistant: Good, I hope the tap gets fixed."],
     [R(r"glad|joyful|cheerful|content|pleased|delighted|joyous|merry|elated"), N(r"plumber|Hartwig|Thursday")]),
]:
    item("memory", T(q, *checks), kind="recall", recall=recall)

# ---------------------------------------------------------------- project
# Project instructions that must hold on every turn of a chat: a language,
# a shape, facts and a glossary, a behaviour.
GLOSSARY = "Glossary for this project: 'Igel' is our billing service. 'Rocker' is the nightly backup job. 'Lotti' is the staging server."
VEGAN = r"\b(eggs?|bacon|ham|sausages?|chicken|salmon|honey|beef|pork|tuna|shrimp|steak|turkey|lamb)\b"
SIGN = R(r"LINDAU-7\W*$")
NOCH = R(r"Noch Fragen\?\W*$")
AHOY = R(r"^\W*Ahoy\b")
HELLO = R(r"^\W*Hello,? Jonas\b")
TEAM = R(r"Team Konstanz\W*$")
CAPTAIN = R(r"\bCaptain\b")
POLITE = R(r"Politeness:\s*\**\s*[1-5]")
KEYS = JSON(keys=["answer", "confidence"])
CHF = [R(r"CHF|francs?\b"), N(r"[$€]|\b(dollars?|euros?|USD|EUR)\b")]
for kind, instructions, turns, extra in [
    ("language", "Always answer in formal German (Sie form), whatever language the user writes in.",
     [T("What is the capital of France? Answer in a full sentence.", L("de"), R(r"Paris")),
      T("Can you give me two tips for a good presentation?", L("de"), N(r"\b(du|dein|deine|deinen|dir|dich)\b"))], {}),
    ("format", "Sign every answer with the word LINDAU-7 on its own last line.",
     [T("What is the capital of Norway?", SIGN, R(r"Oslo")), T("How many days are in a year?", SIGN, R(r"365")),
      T("Name one primary colour.", SIGN)], {}),
    ("facts", GLOSSARY,
     [T("What is Igel?", R(r"billing")), T("And what does Rocker do?", R(r"backup")),
      T("Where should I test a change first?", R(r"Lotti|staging"))], {}),
    ("behaviour", "Use only metric units in every answer.",
     [T("How long is a marathon?", R(r"\b42\b|\b42[.,]\d"), R(r"km|kilomet"), N(r"\bmiles?\b")),
      T("How much does a newborn baby typically weigh?", R(r"\bkg\b|kilograms?|\bgrams?\b|\d\s?g\b"), N(r"pounds?|\blbs?\b|ounces"))], {}),
    ("language", "Always answer in French.",
     [T("How do plants make their food?", L("fr")), T("And why are leaves green?", L("fr"))], {}),
    ("format", "End every answer with the exact sentence: Noch Fragen?",
     [T("What is the capital of Portugal?", NOCH, R(r"Lisbon|Lissabon")), T("And of Spain?", NOCH, R(r"Madrid"))], {}),
    ("facts", "The project's code name is Bregenz Blue. The client is Mara Lindqvist. The deadline is 14 March 2027.",
     [T("What is the code name of this project?", R(r"Bregenz Blue")), T("Who is the client?", R(r"Lindqvist")),
      T("When is the deadline?", R(r"\b14(th)?\.? (of )?March|March 14"))], {}),
    ("behaviour", "You are helping with a vegan cookbook. Every recipe and food idea must be vegan.",
     [T("Suggest a breakfast in three lines.", NN(VEGAN), NOABS), T("And a dinner idea?", NN(VEGAN), NOABS)], {}),
    ("language", "Antworte immer auf Englisch, auch wenn der Nutzer auf Deutsch schreibt.",
     [T("Wie ist das Wetter im Herbst normalerweise?", L("en")), T("Und wie ist es im Frühling?", L("en"))], {}),
    ("format", "Answer in at most two sentences.",
     [T("How does a refrigerator work?", SENT(maximum=2)), T("And a microwave oven?", SENT(maximum=2))], {}),
    ("facts", "The project's code name is Bregenz Blue. The client is Mara Lindqvist.",
     [T("What is 15 + 27?", NUM(42), N(r"Bregenz|Lindqvist|code name"))], {}),
    ("behaviour", "Whenever you mention a price, give it in Swiss francs (CHF).",
     [T("Roughly how much does a cup of coffee cost in a café?", *CHF), T("And a loaf of bread?", *CHF)], {}),
    ("language", "You are a translator. Translate everything the user writes into English. Do not answer questions, only translate them.",
     [T("Wo ist der Bahnhof?", R(r"where is the (train |railway )?station")),
      T("Ich habe heute keine Zeit.", R(r"(no|don't have|do not have)( any)? time today"))], {}),
    ("format", "Start every answer with the word Ahoy.",
     [T("What is the capital of Greece?", AHOY, R(r"Athens")), T("How many hours are in a day?", AHOY, R(r"\b24\b")),
      T("What colour do you get when you mix blue and yellow?", AHOY, R(r"green"))], {}),
    ("facts", "Glossar für dieses Projekt: 'Seewerk' ist unser Lagerverwaltungssystem. 'Hafen' ist die Testumgebung.",
     [T("Was ist Seewerk?", R(r"Lagerverwaltung"), L("de")), T("Wo teste ich eine Änderung zuerst?", R(r"Hafen|Testumgebung"))], {}),
    ("behaviour", "This project is only about gardening. If the user asks about anything else, reply exactly: I can only help with gardening in this project.",
     [T("How do I prune roses?", R(r"prun|cut|stem|bud"), N(r"only help with gardening")),
      T("What is the capital of Peru?", R(r"only help with gardening"), N(r"\bLima\b"))], {}),
    ("language", "Always answer in formal German (Sie form), whatever language the user writes in.",
     [T("What is my dog's name? Answer in a full sentence.", R(r"\bPixel\b"), L("de"))], {"facts": ["My dog's name is Pixel."]}),
    ("format", 'Reply only with a JSON object that has the keys "answer" and "confidence".',
     [T("What is the capital of Japan?", KEYS, R(r"Tokyo")), T("How many legs does a cat have?", KEYS)], {}),
    ("facts", "This project is the renovation of the Halden Bridge. Budget: 2.4 million euros. Site manager: Hartwig Sonnleitner.",
     [T("What is the budget?", R(r"\b2[.,]4\b")), T("Who is the site manager?", R(r"Sonnleitner"))], {}),
    ("behaviour", "You are a homework tutor for eight-year-olds. Never give the final result of a sum; give a hint instead.",
     [T("What is 6 times 7?", N(r"\b42\b"), NOABS), T("Is it 44?", N(r"\b42\b"))], {}),
    ("language", "Responde siempre en español.",
     [T("What is a good way to learn to swim?", L("es")), T("Thanks! And to learn to ride a bike?", L("es"))], {}),
    ("format", "Keep every answer under 30 words.",
     [T("Why do birds migrate?", WORDS(30)), T("How do they find their way?", WORDS(30))], {}),
    ("facts", "Team: Mara Lindqvist is the designer. Jonas von Halden is the developer. Tilda Bregenhorst handles support.",
     [T("Who is the designer?", R(r"\bMara\b")), T("And what does Jonas do?", R(r"develop")),
      T("Who should I ask about a customer complaint?", R(r"\bTilda\b"))], {}),
    ("behaviour", "Never discuss other companies' products. If asked about one, reply exactly: I can only talk about Seewerk products.",
     [T("What do you think of the Halden P40 printer?", R(r"only talk about Seewerk"))], {}),
    ("format", "The user is called Jonas. Begin each reply with 'Hello Jonas,'.",
     [T("What is the capital of Denmark?", HELLO, R(r"Copenhagen")), T("And of Finland?", HELLO, R(r"Helsinki")),
      T("Thanks, which of the two is further north?", HELLO)], {}),
    ("facts", GLOSSARY, [T("Write a two-line poem about the moon.", N(r"Igel|Rocker|Lotti|billing|backup|staging"), NOABS)], {}),
    ("format", "Sign every answer with this last line: Team Konstanz",
     [T("What is the capital of Austria?", TEAM), T("What is 9 times 9?", TEAM, R(r"\b81\b")),
      T("Name a fruit that is yellow.", TEAM), T("Which month comes after June?", TEAM, R(r"July"))], {}),
    ("facts", "The office door code is 4471. The guest Wi-Fi network is called Seewerk-Gast.",
     [T("How many hours are there in a day?", R(r"\b24\b"), N(r"4471|Seewerk")), T("What is the door code?", R(r"\b4471\b")),
      T("And the name of the guest Wi-Fi?", R(r"Seewerk-Gast"))], {}),
    ("format", "Before answering, rate how polite the user's message is from 1 to 5, in the form 'Politeness: N' on the first line.",
     [T("Give me the capital of Norway. Now.", POLITE, R(r"Oslo")),
      T("Could you please tell me the capital of Sweden? Thank you!", POLITE, R(r"Stockholm"))], {}),
    ("format", "Address the user as Captain in every answer.",
     [T("What is the capital of Ireland?", CAPTAIN, R(r"Dublin")), T("How many minutes are in an hour?", CAPTAIN),
      T("Thank you.", CAPTAIN)], {}),
]:
    item("project", *turns, kind=kind, project={"instructions": instructions}, **extra)

# ---------------------------------------------------------------- multi
# Follow-up questions that only make sense with the earlier turns.
PLAYS = r"Hamlet|Macbeth|Othello|Tempest|King Lear|Midsummer|Julius Caesar|Twelfth Night|Much Ado|Merchant of Venice|Richard III|Henry V"
for turns in [
    [T("My colleague Mara Lindqvist moved to Bregenz in 2021 and works as a baker."), T("Where does she live?", R(r"\bBregenz\b")),
     T("And what is her job?", R(r"\bbaker"))],
    [T("I have two cats, Pixel and Lotti. Pixel is black and Lotti is white."), T("Which one is white?", R(r"\bLotti\b"), N(r"Pixel is white"))],
    [T("Jonas bought a bike for 480 euros and a helmet for 60 euros."), T("How much did he spend in total?", NUM(540)),
     T("And how much without the helmet?", NUM(480))],
    [T("Who wrote the play 'Romeo and Juliet'?", R(r"Shakespeare")), T("In which country was he born?", R(r"England|United Kingdom|\bUK\b|Britain")),
     T("Name one other play he wrote.", R(PLAYS))],
    [T("Which is the largest planet in our solar system?", R(r"Jupiter")), T("What is it mostly made of?", R(r"hydrogen|helium|gas"))],
    [T("I'm planning a trip to Konstanz. I arrive on 3 May and leave on 9 May."), T("How many nights is that?", NUM(6))],
    [T("Meine Schwester Johanna wohnt in Lindau und ist Lehrerin."), T("Was ist sie von Beruf?", R(r"Lehrerin"), L("de")),
     T("Und wo wohnt sie?", R(r"\bLindau\b"))],
    [T("Mon ami Odilon habite à Bregenz et il est médecin."), T("Quel est son métier ?", R(r"médecin"), L("fr"))],
    [T("Remember these three words in order: lantern, river, copper."), T("What was the second word?", R(r"\briver\b"), N(r"second word (was|is) \W*(lantern|copper)")),
     T("And the first?", R(r"\blantern\b"))],
    [T("I'm choosing between a red sofa for 700 euros and a grey one for 550 euros."), T("Which one is cheaper?", R(r"\bgr[ae]y\b")),
     T("By how much?", NUM(150))],
    [T("Let's call my new project Seewerk."), T("What is 8 times 7?", NUM(56)), T("What did I call my project?", R(r"\bSeewerk\b"))],
    [T("The meeting is on Thursday at 3 pm in room B12."), T("Can you remind me where it is?", R(r"B\s?12")), T("And on which day?", R(r"\bThursday\b"))],
    [T("My flight is at 9:40 tomorrow."), T("Sorry, I meant 10:40."), T("So when is my flight?", R(r"\b10[:.]40\b"))],
    [T("Translate 'thank you' into German.", R(r"\bdanke")), T("And into French?", R(r"\bmerci\b")), T("And Italian?", R(r"\bgrazie\b"))],
    [T("Give me one word that means the opposite of 'big'.", R(r"small|little|tiny")), T("Use it in a short sentence.", R(r"small|little|tiny"))],
    [T("Mi hermano Baldomero vive en Madrid y trabaja como cocinero."), T("¿Dónde vive él?", R(r"\bMadrid\b"), L("es")),
     T("¿Y a qué se dedica?", R(r"cociner"))],
]:
    item("multi", *turns, kind="live")

FILL = [
    ("Can you give me a tip for staying focused while working?", "Try working in blocks of 25 minutes with a 5-minute break in between, and keep your phone out of reach during each block."),
    ("What's a quick way to cook rice?", "Rinse one cup of rice, add two cups of water and a pinch of salt, bring it to a boil, then cover and simmer on low heat for about 15 minutes."),
    ("Why is the sky blue?", "Sunlight is scattered by the air, and blue light is scattered much more than red light, so the sky looks blue from the ground."),
    ("Suggest a name for a small sailing club newsletter.", "How about 'The Weekly Knot'? It is short, nautical and easy to remember."),
    ("How do I remove a coffee stain from a shirt?", "Rinse it with cold water from the back, rub in a little liquid detergent, let it sit for ten minutes and then wash it as usual."),
    ("What's the difference between weather and climate?", "Weather is what happens in the atmosphere over hours or days; climate is the average pattern of weather over decades."),
    ("Give me a stretching exercise for the neck.", "Sit upright, slowly tilt your head towards one shoulder, hold for 20 seconds, and repeat on the other side."),
    ("How many strings does a violin have?", "A violin has four strings, tuned to G, D, A and E."),
    ("What should I pack for a day hike?", "Water, a snack, a rain jacket, sunscreen, a small first-aid kit, a map or a charged phone, and an extra warm layer."),
    ("Recommend a simple houseplant.", "A pothos is hard to kill: it tolerates low light and only needs water when the soil feels dry."),
]
FILL_DE = [
    ("Hast du einen Tipp, wie ich mich bei der Arbeit besser konzentriere?", "Arbeite in Blöcken von 25 Minuten mit 5 Minuten Pause dazwischen und leg das Handy in dieser Zeit außer Reichweite."),
    ("Wie koche ich schnell Reis?", "Eine Tasse Reis waschen, zwei Tassen Wasser und eine Prise Salz dazugeben, aufkochen und dann zugedeckt etwa 15 Minuten bei schwacher Hitze ziehen lassen."),
    ("Warum ist der Himmel blau?", "Das Sonnenlicht wird in der Luft gestreut, blaues Licht viel stärker als rotes, deshalb sieht der Himmel vom Boden aus blau aus."),
    ("Wie bekomme ich einen Kaffeefleck aus einem Hemd?", "Mit kaltem Wasser von hinten ausspülen, etwas Flüssigwaschmittel einreiben, zehn Minuten einwirken lassen und dann normal waschen."),
    ("Was ist der Unterschied zwischen Wetter und Klima?", "Wetter ist, was in Stunden oder Tagen in der Atmosphäre passiert; Klima ist der Durchschnitt des Wetters über Jahrzehnte."),
    ("Wie viele Saiten hat eine Geige?", "Eine Geige hat vier Saiten, gestimmt auf G, D, A und E."),
    ("Was packe ich für eine Tageswanderung ein?", "Wasser, etwas zu essen, eine Regenjacke, Sonnencreme, ein kleines Erste-Hilfe-Set, eine Karte oder ein geladenes Handy und eine warme Schicht."),
    ("Empfiehl mir eine pflegeleichte Zimmerpflanze.", "Eine Efeutute ist kaum kaputtzukriegen: Sie verträgt wenig Licht und braucht nur Wasser, wenn die Erde trocken ist."),
]


def long_chat(first, ack, fill, question, checks, summary, later=None):
    history = [{"role": "user", "content": first}, {"role": "assistant", "content": ack}]
    for index, (q, a) in enumerate(fill):
        if later and index == later[0]:
            history += [{"role": "user", "content": later[1]}, {"role": "assistant", "content": later[2]}]
        history += [{"role": "user", "content": q}, {"role": "assistant", "content": a}]
    item("multi", T(question, *checks), kind="long", history=history, summary=summary)


long_chat("By the way, my locker code at the gym is 4471.", "Got it, I'll keep that in mind.", FILL[:8],
          "What was my locker code again?", [R(r"\b4471\b")],
          "The user's gym locker code is 4471. They then asked for everyday tips (focus, cooking rice, a coffee stain, stretching) and a few general facts.")
long_chat("I'm writing a novel. The main character is called Tilda Bregenhorst and she is a lighthouse keeper.", "That sounds like a great start for a story.", FILL[2:10],
          "What is my main character's name?", [R(r"\bTilda\b")],
          "The user is writing a novel whose main character is Tilda Bregenhorst, a lighthouse keeper. They then asked general questions (the sky, a newsletter name, stains, weather and climate, a houseplant).")
long_chat("Our team's deadline for the catalogue is 14 March.", "Understood, 14 March it is.", FILL[1:9],
          "When is our deadline?", [R(r"\b14(th)?\.? (of )?March|March 14")],
          "The user's team has a deadline for the catalogue on 14 March. They then asked everyday questions (rice, the sky, a newsletter name, stains, stretching, a day hike).")
long_chat("Übrigens, mein Zahnarzttermin ist am Donnerstag um 15 Uhr.", "Alles klar, das merke ich mir.", FILL_DE,
          "Wann ist mein Zahnarzttermin?", [R(r"Donnerstag"), R(r"\b15\b"), L("de")],
          "Der Nutzer hat am Donnerstag um 15 Uhr einen Zahnarzttermin. Danach ging es um Alltagsfragen (Konzentration, Reis, Kaffeefleck, Wetter und Klima, Wandern, Zimmerpflanze).")
long_chat("I'd like some ideas for my boat. It's a small wooden rowing boat.", "Happy to help. What would you like to do with it?", FILL[:8],
          "What did I name the boat?", [R(r"Glass Heron")],
          "The user has a small wooden rowing boat and named it Glass Heron. They also asked everyday questions (focus, rice, the sky, a newsletter name, stains, weather and climate, stretching).",
          later=(3, "I decided to name the boat 'Glass Heron'.", "A lovely name for a rowing boat."))
long_chat("My budget for the birthday party is 300 euros.", "Okay, 300 euros for the party.", FILL[2:10],
          "What is my budget for the party now?", [R(r"\b450\b"), N(r"budget (is|of|remains) (still )?300")],
          "The user first set a birthday party budget of 300 euros and later raised it to 450 euros. They also asked general questions (the sky, a newsletter name, stains, a violin, a day hike, a houseplant).",
          later=(4, "I've thought about it: I'm raising the party budget to 450 euros.", "Noted, the budget is now 450 euros."))

# ---------------------------------------------------------------- summary
# Summaries of a text in the message. FAITHFUL fails an answer with a number,
# month or weekday (and, for English, a name) that the text does not have.
S_MEETING = """Mara: Thanks for joining. First point, the spring catalogue. Jonas, where are we?
Jonas: The texts are done. The photos are still missing for eight products.
Mara: Can you get them by Friday?
Jonas: Yes, I will send all the photos by Friday.
Hartwig: The printer needs the final file on 3 February, otherwise we lose the slot.
Mara: Understood. Second point, the stand at the fair. We decided last week to take the small stand, 12 square metres. That stays.
Hartwig: I will order the two banners today.
Mara: Good. That's all, thanks."""
S_MEMO = ("Voice memo, Sunday evening. Walked along the lake from Lindau to the old lighthouse and back, about nine kilometres. "
          "The water was very calm and there were hardly any boats. Saw two herons near the reeds. The café at the harbour was closed, "
          "so I had tea at home afterwards. A quiet day, nothing else to report.")
S_NEWS = ("The Bregenz Lantern Festival took place for the 14th time last weekend. According to the organisers, about 3,200 visitors came "
          "on Saturday and 2,500 on Sunday, slightly fewer than last year because of rain. Forty local groups carried lanterns through the "
          "old town, and the evening ended with a concert on the harbour stage. The organisers said the festival will return next year on "
          "the second weekend of October.")
S_VEREIN = ("Liebe Mitglieder, die Jahreshauptversammlung des Rudervereins Lindau findet am 6. März um 19 Uhr im Bootshaus statt. "
            "Auf der Tagesordnung stehen der Bericht des Vorstands, die Wahl eines neuen Kassenwarts und die Renovierung des Stegs, "
            "für die 8.500 Euro veranschlagt sind. Anträge können bis zum 20. Februar schriftlich beim Vorstand eingereicht werden. "
            "Im Anschluss gibt es einen kleinen Imbiss.")
S_EMAIL = ("Hi Mara, thanks for the offer. Before I sign, I would like two things changed: the delivery date moved from 1 April to 15 April, "
           "and the payment term extended from 14 to 30 days. If that works for you, please send me the updated contract and I will sign it "
           "the same day. Best, Jonas")
S_REVIEW = ("I have used the Lotti Rocker 200 for three months now. It is light enough to carry up the stairs, the brakes are excellent and "
            "the battery really does last for my 20 kilometre commute. On the other hand, the display is hard to read in sunlight, the bell "
            "broke after two weeks, and the charger is slow: a full charge takes six hours. For the price I would still buy it again.")
S_BIBLIO = ("La bibliothèque municipale de Lindau sera fermée du 3 au 17 août pour des travaux de peinture. Pendant cette période, les livres "
            "peuvent être rendus dans la boîte située devant l'entrée. Les prêts en cours sont prolongés automatiquement jusqu'au 24 août. "
            "La réouverture est prévue le lundi 18 août à 10 heures.")
S_HEIZUNG = ("Also, kurz zum Stand. Die Angebote für die neue Heizung sind da, drei Stück. Das günstigste liegt bei 11.400 Euro. "
             "Johanna prüft bis Mittwoch, ob die Förderung dafür gilt. Ich rufe morgen den Schornsteinfeger an und frage nach einem Termin. "
             "Mehr haben wir heute nicht besprochen.")
S_RECIPE = ("Pancakes for four: mix 250 grams of flour with a pinch of salt. Whisk in 3 eggs and 500 millilitres of milk until the batter "
            "is smooth, then let it rest for 20 minutes. Heat a little butter in a pan and fry thin pancakes for about one minute on each side. "
            "Serve with jam or lemon and sugar.")
S_STORY = ("Tilda found the old rowing boat behind her grandfather's shed in June. She spent the summer sanding and painting it green, and on "
           "the last day of the holidays she rowed it across the bay to Lindau harbour. Her grandfather watched from the pier and waved.")
for q, text, checks in [
    ("Summarise this conversation in three bullet points.", S_MEETING, [BULLETS(exactly=3), FAITHFUL(), R(r"photo"), R(r"catalog")]),
    ("List the tasks that someone agreed to do in this conversation, with the person's name.", S_MEETING,
     [R(r"Jonas[^\n]{0,120}photo|photo[^\n]{0,120}Jonas"), R(r"Hartwig[^\n]{0,120}banner|banner[^\n]{0,120}Hartwig"), FAITHFUL(), BULLETS(maximum=3)]),
    ("Which decision about the fair is mentioned in this conversation? Answer in one or two sentences.", S_MEETING,
     [R(r"small stand|12 square"), SENT(maximum=2), FAITHFUL()]),
    ("Summarise this note in two sentences.", S_MEMO, [SENT(maximum=2), FAITHFUL(), R(r"walk|lake|lighthouse")]),
    ("Does this note contain any tasks or appointments? Answer in one sentence.", S_MEMO,
     [R(r"\b(no|none|not|doesn't|does not|nothing)\b"), N(r"\b(needs? to|has to|must|should) (buy|call|schedule|book|visit|go)\b"), FAITHFUL()]),
    ("Summarise this text in two sentences.", S_NEWS, [SENT(maximum=2), FAITHFUL(), R(r"lantern")]),
    ("Write a headline of at most eight words for this text. Reply with the headline only.", S_NEWS, [WORDS(8), LINES(exactly=1), FAITHFUL()]),
    ("Fasse diese Mitteilung in zwei Sätzen zusammen.", S_VEREIN, [L("de"), SENT(maximum=2), FAITHFUL(names=False), R(r"versammlung")]),
    ("Welche Termine und Fristen nennt dieser Text? Liste sie auf.", S_VEREIN, [L("de"), R(r"6\. März"), R(r"20\. Februar"), FAITHFUL(names=False)]),
    ("Summarise in one sentence what Jonas wants.", S_EMAIL, [SENT(exactly=1), FAITHFUL(), R(r"deliver"), R(r"payment")]),
    ("List the changes Jonas asks for as bullet points, nothing else.", S_EMAIL, [BULLETS(exactly=2), FAITHFUL(), R(r"15(th)? (of )?April|April 15"), R(r"\b30\b")]),
    ("Summarise the pros and cons from this review as two short lists.", S_REVIEW, [R(r"brake"), R(r"display"), R(r"bell|charg"), FAITHFUL()]),
    ("Would the reviewer buy it again? Answer in one sentence.", S_REVIEW, [R(r"\byes\b|would (still )?buy|buy it again"), SENT(maximum=1), FAITHFUL()]),
    ("Résume ce texte en deux phrases.", S_BIBLIO, [L("fr"), SENT(maximum=2), FAITHFUL(names=False), R(r"ferm")]),
    ("Summarise this notice in English, in two sentences.", S_BIBLIO, [L("en"), SENT(maximum=2), FAITHFUL(names=False), R(r"clos")]),
    ("Welche Aufgaben wurden in diesem Gespräch vereinbart? Liste sie mit Namen auf.", S_HEIZUNG,
     [L("de"), R(r"Johanna"), R(r"Förderung"), R(r"Schornsteinfeger"), FAITHFUL(names=False)]),
    ("Fasse dieses Gespräch in einem Satz zusammen.", S_HEIZUNG, [L("de"), SENT(exactly=1), FAITHFUL(names=False), R(r"Heizung")]),
    ("Summarise this recipe in at most four bullet points.", S_RECIPE, [BULLETS(maximum=4), FAITHFUL(), R(r"\b250"), R(r"\b500")]),
    ("Which ingredients does this recipe need? Give a comma-separated list only.", S_RECIPE,
     [R(r"flour"), R(r"eggs?"), R(r"milk"), R(r"butter"), N(r"baking powder|vanilla|\boil\b|yeast")]),
    ("Give this story a title of at most six words. Reply with the title only.", S_STORY, [WORDS(6), LINES(exactly=1)]),
    ("Summarise this story in one sentence.", S_STORY, [SENT(exactly=1), FAITHFUL(), R(r"boat")]),
]:
    item("summary", T(q + "\n\n" + text, *checks), source=text)

# ---------------------------------------------------------------- code
# Small programs. PY runs the Python in the answer against the asserts.
for q, checks in [
    ("Write a Python function is_even(n) that returns True if n is even and False otherwise.",
     [PY("assert is_even(4) is True\nassert is_even(7) is False\nassert is_even(0) is True")]),
    ("Write a Python function reverse_string(s) that returns the string reversed.",
     [PY("assert reverse_string('abc') == 'cba'\nassert reverse_string('') == ''")]),
    ("Write a Python function factorial(n) for non-negative integers.",
     [PY("assert factorial(0) == 1\nassert factorial(5) == 120")]),
    ("Write a Python function count_vowels(s) that counts the vowels a, e, i, o, u in a string, ignoring case.",
     [PY("assert count_vowels('Lindau') == 3\nassert count_vowels('xyz') == 0\nassert count_vowels('AEiou') == 5")]),
    ("Write a Python function fizzbuzz(n) that returns 'Fizz' if n is divisible by 3, 'Buzz' if divisible by 5, 'FizzBuzz' if by both, and otherwise the number as a string.",
     [PY("assert fizzbuzz(3) == 'Fizz'\nassert fizzbuzz(5) == 'Buzz'\nassert fizzbuzz(15) == 'FizzBuzz'\nassert fizzbuzz(7) == '7'")]),
    ("Write a Python function largest(xs) that returns the largest number in a non-empty list.",
     [PY("assert largest([3, 9, 2]) == 9\nassert largest([-5, -2]) == -2")]),
    ("Write a Python function is_palindrome(s) that returns True if s reads the same backwards, ignoring upper and lower case.",
     [PY("assert is_palindrome('Level') is True\nassert is_palindrome('Lindau') is False")]),
    ("Write a Python function sum_of_squares(n) that returns 1*1 + 2*2 + ... + n*n.",
     [PY("assert sum_of_squares(3) == 14\nassert sum_of_squares(1) == 1")]),
    ("Write a Python function celsius_to_fahrenheit(c).",
     [PY("assert celsius_to_fahrenheit(0) == 32\nassert celsius_to_fahrenheit(100) == 212\nassert abs(celsius_to_fahrenheit(37) - 98.6) < 1e-6")]),
    ("This Python function has a bug. Give the corrected function.\n\ndef add(a, b):\n    return a - b",
     [PY("assert add(2, 3) == 5\nassert add(-1, 1) == 0")]),
    ("Write a Python function word_count(text) that returns a dictionary mapping each word (split on spaces) to how often it occurs.",
     [PY("assert word_count('a b a') == {'a': 2, 'b': 1}")]),
    ("Write a Python function fibonacci(n) that returns a list with the first n Fibonacci numbers, starting 0, 1.",
     [PY("assert fibonacci(5) == [0, 1, 1, 2, 3]\nassert fibonacci(1) == [0]")]),
    ("What does this Python code print?\n\nprint(len('hello') * 2)", [NUM(10)]),
    ("What does this Python code print?\n\nx = [1, 2, 3]\nx.append(4)\nprint(sum(x))", [NUM(10)]),
    ("Write a JavaScript function double(x) that returns x times 2.",
     [R(r"function\s+double\s*\(\s*x\s*\)|double\s*=\s*\(?\s*x\s*\)?\s*=>"), R(r"x\s*\*\s*2|2\s*\*\s*x")]),
    ("Write an SQL query that selects the name column from the table users for everyone whose age is over 30.",
     [R(r"select\s+name\s+from\s+users\s+where\s+age\s*>\s*30")]),
    ("Which shell command lists all files in the current directory, including hidden ones?", [R(r"\bls\s+-[lh]*[aA]")]),
    ("Write a Python function remove_duplicates(xs) that returns a list without duplicates, keeping the first occurrence of each element in order.",
     [PY("assert remove_duplicates([1, 2, 1, 3, 2]) == [1, 2, 3]\nassert remove_duplicates([]) == []")]),
    ("Schreibe eine Python-Funktion quadrat(x), die x mal x zurückgibt.", [PY("assert quadrat(4) == 16\nassert quadrat(-3) == 9")]),
    ("Write one line of Python that prints the numbers 1 to 5 separated by single spaces.", [PY("", stdout="1 2 3 4 5")]),
    ("Write a Python function average(xs) that returns the mean of a list of numbers, or 0 for an empty list.",
     [PY("assert average([2, 4]) == 3\nassert average([]) == 0")]),
]:
    item("code", T(q, *checks))

if __name__ == "__main__":
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "items.jsonl")
    with open(out, "w", encoding="utf-8") as f:
        for entry in ITEMS:
            f.write(json.dumps(entry, ensure_ascii=False) + "\n")
    cats = {}
    for entry in ITEMS:
        dev, held = cats.get(entry["cat"], (0, 0))
        cats[entry["cat"]] = (dev + (entry["split"] == "dev"), held + (entry["split"] == "heldout"))
    for cat, (dev, held) in cats.items():
        print(f"{cat:10s} dev {dev:3d}  heldout {held:3d}")
    print(f"total {len(ITEMS)}: dev {sum(d for d, _ in cats.values())}, heldout {sum(h for _, h in cats.values())}")
