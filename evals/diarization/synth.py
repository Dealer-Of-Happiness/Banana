#!/usr/bin/env python3
"""Synthesize invented two- and three-speaker conversations with `say`,
with a ground-truth timeline (who speaks when), for diarization tests.

Usage: synth.py OUTDIR
Writes OUTDIR/<name>.wav (16 kHz mono) and OUTDIR/<name>.truth.json.
"""
import array, json, os, subprocess, sys, wave, random

OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
RATE = 16000

DE_2 = [
    ("A", "Guten Morgen, Mara. Hast du die Unterlagen für den Umzug nach Lindau schon durchgesehen?"),
    ("B", "Ja, gestern Abend. Der Mietvertrag ist in Ordnung, aber die Kaution ist höher als besprochen."),
    ("A", "Wie hoch genau?"),
    ("B", "Dreitausendzweihundert Euro statt zweitausendachthundert. Das steht auf Seite vier."),
    ("A", "Dann rufe ich morgen früh die Hausverwaltung in Bregenz an und frage nach. Vielleicht ist das ein Tippfehler."),
    ("B", "Gute Idee. Ich kümmere mich in der Zwischenzeit um den Transporter. Der Verleih in Konstanz hat am Samstag noch einen frei."),
    ("A", "Samstag passt. Wann müssen wir ihn abholen?"),
    ("B", "Um acht Uhr, und bis achtzehn Uhr muss er zurück sein."),
    ("A", "Das wird knapp, aber es geht. Ich frage Jonas, ob er beim Tragen hilft."),
    ("B", "Er hat schon zugesagt. Er bringt auch die Sackkarre mit."),
    ("A", "Sehr gut. Dann fehlen nur noch die Kartons."),
    ("B", "Vierzig Stück habe ich bestellt, sie kommen am Donnerstag."),
    ("A", "Perfekt. Dann sprechen wir am Freitag noch einmal kurz, ob alles da ist."),
    ("B", "Einverstanden. Bis Freitag."),
]

EN_2 = [
    ("A", "Thanks for joining. I want to go through the launch plan for the reading app before Thursday."),
    ("B", "Sure. The beta went out to two hundred testers last week, and we have forty one reports so far."),
    ("A", "Anything serious?"),
    ("B", "Two crashes on older tablets, both in the import screen. The rest is wording and layout."),
    ("A", "Can the crashes be fixed by Wednesday?"),
    ("B", "One is fixed already. The other needs a day, maybe a day and a half."),
    ("A", "Then we keep Thursday, but only if the second fix is in by Wednesday evening. Otherwise we move to the following Monday."),
    ("B", "Agreed. I will write to the testers tonight and ask them to try the import again."),
    ("A", "Good. What about the store page?"),
    ("B", "The screenshots are done. The description still needs the paragraph about offline reading."),
    ("A", "I will write that paragraph this afternoon and send it to you."),
    ("B", "Great. Then I will upload everything tomorrow morning."),
    ("A", "One more thing. The price stays at four ninety nine for the first month."),
    ("B", "Understood. I will set that in the store today."),
]

DE_3 = [
    ("A", "Dann fangen wir an. Heute geht es um das Sommerfest des Rudervereins in Lindau."),
    ("B", "Ich habe mit dem Wirt gesprochen. Er kann für hundertzwanzig Personen kochen, mehr nicht."),
    ("C", "Das reicht. Bisher haben sich sechsundneunzig angemeldet."),
    ("A", "Gut. Was kostet das Essen pro Person?"),
    ("B", "Achtzehn Euro, Getränke gehen extra."),
    ("C", "Die Getränke besorge ich beim Großhandel in Bregenz. Dort bekommen wir zehn Prozent Rabatt."),
    ("A", "Sehr schön. Wer kümmert sich um die Musik?"),
    ("C", "Die Band aus Konstanz hat abgesagt. Ich suche bis Mittwoch einen Ersatz."),
    ("B", "Mein Nachbar legt Platten auf. Ich frage ihn heute Abend."),
    ("A", "Dann machen wir das so. Mara fragt den Nachbarn, Jonas sucht parallel eine Band."),
    ("C", "Und das Zelt?"),
    ("A", "Das Zelt bestelle ich selbst. Es muss am Freitag um vierzehn Uhr stehen."),
    ("B", "Brauchen wir eine Genehmigung von der Stadt?"),
    ("A", "Ja, der Antrag liegt schon beim Ordnungsamt. Die Antwort kommt nächste Woche."),
    ("C", "Dann treffen wir uns am Dienstag wieder, sobald die Antwort da ist."),
    ("B", "Dienstag um neunzehn Uhr im Bootshaus."),
    ("A", "Einverstanden. Danke euch beiden."),
]

EN_3 = [
    ("A", "Let's start. Three points today: the budget, the new hire, and the move to the second floor."),
    ("B", "On the budget, we spent sixty two thousand of the eighty thousand we planned for this quarter."),
    ("C", "That leaves room for the two workstations I asked for."),
    ("A", "How much are they?"),
    ("C", "Three thousand four hundred each, so six thousand eight hundred together."),
    ("B", "That fits. I will approve the order today."),
    ("A", "Good. The new hire starts on the first of March. Who prepares her first week?"),
    ("C", "I can do that. I will write the plan by Friday."),
    ("B", "She also needs a laptop and a badge."),
    ("A", "I will ask the front desk for the badge. The laptop is your part."),
    ("B", "Fine, I will order it with the workstations."),
    ("A", "Last point. The move to the second floor is planned for the weekend of the fourteenth."),
    ("C", "Do we have to pack ourselves?"),
    ("A", "Only personal things. The movers take desks and screens."),
    ("B", "Then everyone should label their boxes by Thursday the twelfth."),
    ("C", "I will send a reminder to the team on Monday."),
    ("A", "Thank you. That is all for today."),
]

# Same-gender pairs on purpose in the "same" sets: a man and a woman are
# the easy case.
SETS = {
    "de2_mixed": (DE_2, {"A": "Anna", "B": "Reed (German (Germany))"}),
    "de2_same":  (DE_2, {"A": "Reed (German (Germany))", "B": "Rocko (German (Germany))"}),
    "en2_mixed": (EN_2, {"A": "Samantha", "B": "Daniel"}),
    "en2_same":  (EN_2, {"A": "Daniel", "B": "Reed (English (US))"}),
    "de3":       (DE_3, {"A": "Anna", "B": "Reed (German (Germany))", "C": "Sandy (German (Germany))"}),
    "en3":       (EN_3, {"A": "Samantha", "B": "Daniel", "C": "Reed (English (US))"}),
}


def synth(voice, text, path):
    subprocess.run(["say", "-v", voice, "-o", path, "--data-format=LEI16@16000", text], check=True)
    with wave.open(path, "rb") as w:
        assert w.getframerate() == RATE and w.getnchannels() == 1 and w.getsampwidth() == 2
        return w.readframes(w.getnframes())


def trim(pcm):
    """Drop leading and trailing near-silence so the truth times are speech."""
    a = array.array("h"); a.frombytes(pcm)
    thr = 200
    start = 0
    while start < len(a) and abs(a[start]) < thr: start += 1
    end = len(a)
    while end > start and abs(a[end - 1]) < thr: end -= 1
    return a[start:end].tobytes()


for seed, (name, (script, voices)) in enumerate(SETS.items()):
    rng = random.Random(seed + 7)
    out = bytearray()
    truth = []
    out += b"\x00\x00" * int(RATE * 0.5)
    for index, (speaker, text) in enumerate(script):
        tmp = os.path.join(OUT, f"_{name}_{index}.wav")
        pcm = trim(synth(voices[speaker], text, tmp))
        os.remove(tmp)
        start = len(out) / 2 / RATE
        out += pcm
        end = len(out) / 2 / RATE
        truth.append({"speaker": speaker, "start": round(start, 3), "end": round(end, 3), "text": text})
        out += b"\x00\x00" * int(RATE * rng.uniform(0.25, 0.9))
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(bytes(out))
    json.dump({"voices": voices, "turns": truth}, open(os.path.join(OUT, name + ".truth.json"), "w"), ensure_ascii=False, indent=1)
    print(name, round(len(out) / 2 / RATE, 1), "s", len(script), "turns")
