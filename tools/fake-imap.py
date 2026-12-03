#!/usr/bin/env python3
"""Zwei Schein-Postfächer (IMAP und SMTP, ohne TLS) nur für Selbsttest, Bilder und Klickprobe, auf 127.0.0.1.
Aufruf: python3 tools/fake-imap.py <datei>: nimmt zwei freie Anschlüsse und schreibt „imap,smtp“ in <datei>.

Postfächer (wie in docs/research/email.md gemessen):
  anna@gmail.com           Passwort „abcdefghijklmnop“  Gmail-artig: [Gmail]/…-Ordner mit SPECIAL-USE, X-GM-THRID,
                                                         kein LIST-STATUS (Mothership fragt STATUS je Ordner)
  anna@mueller-design.de   Passwort „Sommer-2026“       IONOS-artig: LIST … RETURN (SPECIAL-USE STATUS …), „Gesendete
                                                         Objekte“ mit \\Sent, ein Ordner „Sent“ ohne Attribut, Namen in
                                                         modified UTF-7, ein Name als eingebettete Daten
Erlaubt ist nur, was die Stories S-054 bis S-062 brauchen: lesen (EXAMINE, SELECT, SEARCH, FETCH mit BODY.PEEK), in
einem mit SELECT geöffneten Ordner UID STORE von \\Seen, \\Flagged und \\Draft, APPEND (Gesendet, Entwürfe), und:
  Gmail-artig (ohne MOVE und UIDPLUS, wie vor der Anmeldung gemessen): Ordner sind Labels. UID COPY setzt ein Label (in den
    Papierkorb: nur noch \\Trash), UID STORE ±X-GM-LABELS nimmt oder setzt Labels; \\Deleted, EXPUNGE und MOVE gibt es nicht.
  IONOS-artig (mit MOVE und UIDPLUS): UID MOVE und UID COPY mit COPYUID, \\Deleted und UID EXPUNGE nur für genannte UIDs,
    APPEND mit APPENDUID; ein einfaches EXPUNGE (alle \\Deleted im Ordner) ist verboten.
Alles andere (CREATE, DELETE, RENAME, EXPUNGE ohne UID, BODY ohne PEEK, STORE nach EXAMINE) bekommt „BAD verboten“ oder „NO“.
SMTP: EHLO, AUTH PLAIN, MAIL FROM (bei IONOS nur Absender der eigenen Domain), RCPT TO, DATA. Nichts geht nach außen: die
Nachricht landet als .eml mit Umschlag (.json) im Ordner <datei>.smtp; an eines der beiden Schein-Postfächer kommt sie dort
in den Eingang (so prüft der Selbsttest „neue Mail“), Gmail legt sie dazu selbst in „Gesendet“ ab.
Nur für Prüfungen: „XSCHEIN UIDVALIDITY <Ordner>“ ändert die UIDVALIDITY eines Ordners (als hätte der Server ihn neu
angelegt); STATUS auf „Steuer &- Belege“ antwortet NO (eine Zahl, die nicht kommt, darf die Ordnerliste nicht kosten)."""
import base64, datetime, email, email.policy, json, os, re, socketserver, sys, threading

JETZT = datetime.datetime.now(datetime.timezone.utc)
SPERRE = threading.Lock()

PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAeAAAAB4CAIAAACl9LZYAAABX0lEQVR42u3UMQ0AAAgEsReFOJQzYwOSJlVww6V6ADgoEgAYNAAGDWDQABg0gEEDYNAAGDSAQQNg0AAGDYBBA2DQAAYNgEEDGDQABg1g0AAYNAAGDWDQABg0gEEDYNAAGDSAQQNg0AAGDYBBAxg0AAYNgEEDGDQABg1g0AAYNAAGDWDQABg0gEEDYNAABq0CgEEDYNAABg2AQQMYNAAGDYBBAxg0AAYNYNAAGDQABg1g0AAYNIBBA2DQAAYNgEEDYNAABg2AQQMYNAAGDYBBAxg0AAYNYNAAGDSAQQNg0AAYNIBBA2DQAAYNgEEDYNAABg2AQQMYNAAGDWDQKgAYNAAGDWDQABg0gEEDYNAAGDSAQQNg0AAGDYBBA2DQAAYNgEEDGDQABg1g0AAYNAAGDWDQABg0gEEDYNAAGDSAQQNg0AAGDYBBAxg0AAYNgEEDGDQABg1g0AAYNAAGDfDDAui7d4J/sZPbAAAAAElFTkSuQmCC")
PDF = b"%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[]/Count 0>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n"


def qp(text):
    """quoted-printable mit CRLF, Zeilen höchstens 76 Zeichen."""
    aus = []
    for zeile in text.split("\n"):
        stueck = ""
        for b in zeile.encode("utf-8"):
            c = chr(b) if 33 <= b <= 126 and b != 61 else ("=%02X" % b if b != 32 else " ")
            if len(stueck) + len(c) > 75:
                aus.append(stueck + "=")
                stueck = ""
            stueck += c
        aus.append(stueck)
    return "\r\n".join(aus).encode()


def b64(daten):
    s = base64.b64encode(daten).decode()
    return "\r\n".join(s[i:i + 76] for i in range(0, len(s), 76)).encode()


def zitat(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


class Teil:
    zaehler = 0

    def __init__(self, typ, sub, body=b"", params=None, enc="7BIT", cid=None, disp=None, dparams=None, kinder=None):
        Teil.zaehler += 1
        self.typ, self.sub, self.body, self.params, self.enc = typ, sub, body, dict(params or {}), enc
        self.cid, self.disp, self.dparams, self.kinder = cid, disp, list(dparams or []), kinder
        if kinder: self.params.setdefault("boundary", "grenze-%d" % Teil.zaehler)

    def kopf(self):
        p = "".join('; %s=%s' % (k, v if "*" in k else zitat(v)) for k, v in self.params.items())
        z = "Content-Type: %s/%s%s\r\n" % (self.typ.lower(), self.sub.lower(), p)
        if not self.kinder: z += "Content-Transfer-Encoding: %s\r\n" % self.enc.lower()
        if self.cid: z += "Content-ID: <%s>\r\n" % self.cid
        if self.disp: z += "Content-Disposition: %s%s\r\n" % (self.disp, "".join("; %s=%s" % (k, v if "*" in k else zitat(v)) for k, v in self.dparams))
        return z.encode()

    def koerper(self):
        if not self.kinder: return self.body
        g = self.params["boundary"].encode()
        aus = b""
        for k in self.kinder: aus += b"--" + g + b"\r\n" + k.kopf() + b"\r\n" + k.koerper() + b"\r\n"
        return aus + b"--" + g + b"--\r\n"

    def struktur(self):
        def plist(d):
            return "(" + " ".join(zitat(k.upper()) + " " + zitat(v) for k, v in d) + ")" if d else "NIL"
        if self.kinder:
            return "(" + "".join(k.struktur() for k in self.kinder) + " %s %s NIL NIL NIL)" % (zitat(self.sub.upper()), plist([("boundary", self.params["boundary"])]))
        felder = [zitat(self.typ.upper()), zitat(self.sub.upper()), plist(list(self.params.items())),
                  zitat("<%s>" % self.cid) if self.cid else "NIL", "NIL", zitat(self.enc.upper()), str(len(self.body))]
        if self.typ.upper() == "TEXT": felder.append(str(self.body.count(b"\n") + 1))
        disp = "(%s %s)" % (zitat(self.disp.upper()), plist(self.dparams)) if self.disp else "NIL"
        felder += ["NIL", disp, "NIL", "NIL"]
        return "(" + " ".join(felder) + ")"

    def finden(self, nummer):
        t = self
        for n in [int(x) for x in nummer.split(".")]:
            if t.kinder: t = t.kinder[n - 1]
            elif n != 1: return None
        return t


def text(s, html=False, charset="utf-8"):
    return Teil("TEXT", "HTML" if html else "PLAIN", qp(s), {"charset": charset}, "QUOTED-PRINTABLE")


class Mail:
    def __init__(self, von, betreff, teil, stunden, an="Anna <anna@gmail.com>", cc=None, gelesen=True, markiert=False,
                 mid=None, antwort=None, refs=None, faden=None, labels=()):
        self.labels = set(labels)
        self.datum = JETZT - datetime.timedelta(hours=stunden)
        k = "From: %s\r\nTo: %s\r\n" % (von, an)
        if cc: k += "Cc: %s\r\n" % cc
        k += "Subject: %s\r\nDate: %s\r\n" % (betreff, self.datum.strftime("%a, %d %b %Y %H:%M:%S +0000"))
        if mid: k += "Message-ID: <%s>\r\n" % mid
        if antwort: k += "In-Reply-To: <%s>\r\n" % antwort
        if refs: k += "References: %s\r\n" % " ".join("<%s>" % r for r in refs)
        k += "MIME-Version: 1.0\r\n"
        self.kopfzeilen = k.encode()
        self.teil = teil
        self.flags = set()
        if gelesen: self.flags.add("\\Seen")
        if markiert: self.flags.add("\\Flagged")
        self.faden = faden

    @staticmethod
    def aus_roh(daten, flags=(), labels=()):
        """Eine Nachricht, wie sie APPEND oder SMTP bringt: Kopf (ohne Content-*) und Teile werden gelesen."""
        m = Mail.__new__(Mail)
        roh = daten.replace(b"\r\n", b"\n")
        kopf, _, _ = roh.partition(b"\n\n")
        zeilen = []
        for z in kopf.split(b"\n"):
            if z[:1] in (b" ", b"\t") and zeilen: zeilen[-1] += b"\r\n" + z
            else: zeilen.append(z)
        m.kopfzeilen = b"".join(z + b"\r\n" for z in zeilen if not z.lower().startswith(b"content-") and not z.lower().startswith(b"mime-version"))
        m.kopfzeilen += b"MIME-Version: 1.0\r\n"
        m.teil = teil_aus(email.message_from_bytes(roh, policy=email.policy.compat32))
        m.flags = set(flags)
        m.labels = set(labels)
        m.faden = None
        m.datum = datetime.datetime.now(datetime.timezone.utc)
        return m

    def kopf(self): return self.kopfzeilen + self.teil.kopf() + b"\r\n"
    def roh(self): return self.kopf() + self.teil.koerper()

    def feld(self, name):
        for zeile in self.kopf().decode("utf-8", "replace").split("\r\n"):
            if zeile.lower().startswith(name.lower() + ":"): return zeile.split(":", 1)[1].strip()
        return ""


def parameter(kopfzeile):
    """Parameter einer Kopfzeile, roh wie geschrieben (filename*=UTF-8''… bleibt so, wie ein Server es weitergibt)."""
    if not kopfzeile: return []
    zeile = re.sub(r"\r?\n[ \t]+", " ", str(kopfzeile))
    return [(k.lower(), (v[1:-1] if v.startswith('"') else v).strip())
            for k, v in re.findall(r';\s*([^=;\s]+)\s*=\s*("[^"]*"|[^;]+)', zeile)]


def teil_aus(nachricht):
    """Ein Teil aus Pythons email-Nachricht (für Nachrichten, die Mothership schickt oder ablegt)."""
    typ, sub = nachricht.get_content_type().split("/")
    params = dict(parameter(nachricht.get("Content-Type")))
    if nachricht.is_multipart():
        t = Teil(typ.upper(), sub.upper(), kinder=[teil_aus(k) for k in nachricht.get_payload()])
        t.params["boundary"] = params.get("boundary", t.params["boundary"])
        return t
    body = nachricht.get_payload(decode=False)
    if isinstance(body, str): body = body.encode("utf-8", "surrogateescape")
    body = body.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
    disp = nachricht.get("Content-Disposition")
    dparams = []
    if disp:
        dparams = parameter(disp)
        disp = str(disp).split(";")[0].strip()
    cid = nachricht.get("Content-ID")
    return Teil(typ.upper(), sub.upper(), body, params, (nachricht.get("Content-Transfer-Encoding") or "7BIT").upper(),
                cid=cid.strip("<> ") if cid else None, disp=disp, dparams=dparams)


def dekodiert(s):
    """=?UTF-8?Q?…?= lesbar machen (für die Suche)."""
    def wort(m):
        roh = m.group(3)
        if m.group(2).upper() == "B": return base64.b64decode(roh).decode(m.group(1), "replace")
        return re.sub(r"=([0-9A-Fa-f]{2})", lambda x: chr(int(x.group(1), 16)), roh.replace("_", " ")).encode("latin-1").decode(m.group(1), "replace")
    return re.sub(r"=\?([^?]+)\?([QqBb])\?([^?]*)\?=", wort, s)


def newsletter_html():
    return ('<html><head><style>h1{color:#1d4ed8}</style><link rel="stylesheet" href="https://shop.example/stil.css"></head><body>'
            '<img src="https://bilder.example.com/banner.png" alt="Banner" width="480" height="120">'
            '<h1>Neue Angebote im Shop</h1><p>Diese Woche: Winterjacken ab 49&nbsp;&euro;.</p>'
            '<p><a href="https://shop.example/angebote">Zu den Angeboten</a></p>'
            '<img src="https://bilder.example.com/p.gif?u=anna" width="1" height="1"></body></html>')


def fotos():
    alt = Teil("MULTIPART", "ALTERNATIVE", kinder=[
        text("Hallo Anna,\nhier die Fotos vom Wochenende. Liebe Grüße, Mia"),
        text('<p>Hallo Anna,</p><p>hier die Fotos vom Wochenende:</p><p><img src="cid:foto1@example.com" alt="Foto"></p>'
             '<p>Liebe Grüße,<br>Mia</p>', html=True)])
    rel = Teil("MULTIPART", "RELATED", kinder=[alt, Teil("IMAGE", "PNG", b64(PNG), {"name": "foto.png"}, "BASE64", cid="foto1@example.com",
                                                          disp="inline", dparams=[("filename", "foto.png")])])
    pdf = Teil("APPLICATION", "PDF", b64(PDF), {"name": "Gruesse.pdf"}, "BASE64", disp="attachment",
               dparams=[("filename*", "UTF-8''Gr%C3%BC%C3%9Fe.pdf")])
    return Teil("MULTIPART", "MIXED", kinder=[rel, pdf])


def rechnung_stadtwerke():
    t = Teil("TEXT", "PLAIN", "Sehr geehrte Frau Müller,\r\nanbei Ihre Rechnung für Dezember.\r\nFreundliche Grüße\r\nIhre Stadtwerke".encode("latin-1"),
             {"charset": "iso-8859-1"}, "8BIT")
    pdf = Teil("APPLICATION", "PDF", b64(PDF), {"name": "Rechnung.pdf"}, "BASE64", disp="attachment", dparams=[("filename", "Rechnung.pdf")])
    return Teil("MULTIPART", "MIXED", kinder=[t, pdf])


def rechnung_ionos():
    t = text("<p>Guten Tag,</p><p>im Anhang finden Sie Ihre Rechnung für November.</p><p>Ihr IONOS Team</p>", html=True)
    pdf = Teil("APPLICATION", "PDF", b64(PDF), {"name": "Rechnung.pdf"}, "BASE64", disp="attachment",
               dparams=[("filename*0*", "UTF-8'de'Rechnung%202026-11"), ("filename*1*", "%E2%80%93A.pdf")])
    return Teil("MULTIPART", "MIXED", kinder=[t, pdf])


def gmail():
    """Gmail-artig: jede Nachricht einmal, mit Labels; die Ordner sind Ansichten darauf (UIDs gelten in allen Ordnern)."""
    eingang = {
        90: Mail("Alt <alt@example.com>", "Alt", text("Schon zehn Tage alt."), 240),
        101: Mail("=?UTF-8?Q?J=C3=BCrgen_M=C3=BCller?= <j@example.com>", "=?UTF-8?Q?Angebot_f=C3=BCr_2027?=",
                  text("Hallo Anna,\nbitte schick mir bis Freitag das Angebot für 2027.\nViele Grüße\nJürgen"), 2, gelesen=False,
                  mid="angebot-1@example.com", faden="1784000000000000101"),
        102: Mail("Shop <news@shop.example>", "Newsletter November",
                  Teil("MULTIPART", "ALTERNATIVE", kinder=[text("Neue Angebote im Shop."), text(newsletter_html(), html=True)]), 1,
                  gelesen=False, mid="news-11@shop.example", faden="1784000000000000102"),
        105: Mail("Tom Weber <tom@example.com>", "Sommerfest", text("Wer kommt zum Sommerfest am Samstag?"), 30,
                  mid="sommerfest-1@example.com", faden="1784000000000000105", cc="Lena <lena@example.com>"),
        104: Mail("Lena Fischer <lena@example.com>", "Re: Sommerfest", text("Ich komme gern und bringe Kuchen mit.\n\n> Wer kommt zum Sommerfest am Samstag?"),
                  28, gelesen=False, mid="sommerfest-2@example.com", antwort="sommerfest-1@example.com",
                  refs=["sommerfest-1@example.com"], faden="1784000000000000105"),
        106: Mail("=?UTF-8?Q?Mia_M=C3=BCller?= <mia@example.com>", "Fotos vom Wochenende", fotos(), 50, markiert=True,
                  mid="fotos-1@example.com", faden="1784000000000000106"),
        107: Mail("Stadtwerke <rechnung@stadtwerke.example>", "Rechnung Dezember", rechnung_stadtwerke(), 74,
                  mid="rechnung-12@stadtwerke.example", faden="1784000000000000107"),
    }
    for m in eingang.values(): m.labels.add("\\Inbox")
    alle = dict(eingang)
    alle.update({1000 + n: Mail("Kalender <kalender@example.com>", "Benachrichtigung %d" % n, text("Erinnerung Nummer %d." % n), 221 - n,
                                mid="erinnerung-%d@example.com" % n, faden=str(1784000000000001000 + n)) for n in range(1, 121)})
    alle[108] = Mail("Stadtwerke <rechnung@stadtwerke.example>", "Rechnung November", rechnung_stadtwerke(), 800, gelesen=False,
                     mid="rechnung-11@stadtwerke.example", labels=["Rechnungen"])
    alle[301] = Mail("Anna <anna@gmail.com>", "Re: Angebot", text("Gern, kommt bis Freitag."), 20, an="j@example.com",
                     mid="re-angebot@gmail.com", labels=["\\Sent"])
    alle[501] = Mail("Gewinn <gewinn@spam.example>", "Sie haben gewonnen!", text("Klicken Sie hier."), 6, gelesen=False, labels=["\\Spam"])
    weg = lambda m: "\\Trash" in m.labels or "\\Spam" in m.labels
    return {
        "passwort": "abcdefghijklmnop", "art": "gmail", "nachrichten": alle,
        "faehig": "IMAP4rev1 UNSELECT IDLE NAMESPACE QUOTA ID XLIST CHILDREN X-GM-EXT-1 COMPRESS=DEFLATE ENABLE CONDSTORE ESEARCH",
        "ordner": [
            ("INBOX", "\\HasNoChildren", lambda m: "\\Inbox" in m.labels and not weg(m)),
            ("[Gmail]", "\\HasChildren \\Noselect", None),
            ("[Gmail]/Alle Nachrichten", "\\All \\HasNoChildren", lambda m: not weg(m) and "\\Draft" not in m.labels),
            ("[Gmail]/Entw&APw-rfe", "\\Drafts \\HasNoChildren", lambda m: "\\Draft" in m.labels and not weg(m)),
            ("[Gmail]/Gesendet", "\\HasNoChildren \\Sent", lambda m: "\\Sent" in m.labels and not weg(m)),
            ("[Gmail]/Markiert", "\\Flagged \\HasNoChildren", lambda m: "\\Flagged" in m.flags and not weg(m)),
            ("[Gmail]/Papierkorb", "\\HasNoChildren \\Trash", lambda m: "\\Trash" in m.labels),
            ("[Gmail]/Spam", "\\HasNoChildren \\Junk", lambda m: "\\Spam" in m.labels and "\\Trash" not in m.labels),
            ("[Gmail]/Wichtig", "\\HasNoChildren \\Important", lambda m: "\\Important" in m.labels and not weg(m)),
            ("Rechnungen", "\\HasNoChildren", lambda m: "Rechnungen" in m.labels and not weg(m)),
            ("Steuer &- Belege", "\\HasNoChildren", lambda m: "Steuer &- Belege" in m.labels and not weg(m)),
        ],
    }


# Gmails Labels für besondere Ordner (für COPY und APPEND).
GMAIL_LABEL = {"INBOX": "\\Inbox", "[Gmail]/Entw&APw-rfe": "\\Draft", "[Gmail]/Gesendet": "\\Sent", "[Gmail]/Papierkorb": "\\Trash",
               "[Gmail]/Spam": "\\Spam", "[Gmail]/Wichtig": "\\Important", "[Gmail]/Alle Nachrichten": None}


def ionos():
    an = "Anna Müller <anna@mueller-design.de>"
    eingang = {
        201: Mail("Kanzlei Weber <info@kanzlei-weber.de>", "Termin Steuerberatung", text("Guten Tag Frau Müller,\nwir bestätigen Ihren Termin am Dienstag um 10 Uhr."),
                  3, an=an, gelesen=False, mid="termin-1@kanzlei-weber.de"),
        204: Mail("Kunde Becker <becker@example.net>", "Logo-Entwurf", text("Hallo Anna, wie weit ist der Logo-Entwurf?"), 26, an=an,
                  mid="logo-1@example.net"),
        202: Mail("Kunde Becker <becker@example.net>", "AW: Logo-Entwurf", text("Danke, der zweite Entwurf gefällt uns am besten."), 5, an=an,
                  gelesen=False, mid="logo-3@example.net", antwort="logo-2@mueller-design.de", refs=["logo-1@example.net", "logo-2@mueller-design.de"]),
        205: Mail("IONOS <rechnung@ionos.example>", "Ihre Rechnung 2026-11", rechnung_ionos(), 30, an=an, mid="rechnung-11@ionos.example"),
    }
    return {
        "passwort": "Sommer-2026", "art": "ionos",
        "faehig": "IMAP4rev1 CHILDREN ENABLE ID IDLE LIST-EXTENDED LIST-STATUS LITERAL- MOVE NAMESPACE SPECIAL-USE THREAD=ORDEREDSUBJECT UIDPLUS UNSELECT",
        "ordner": [
            ("INBOX", "\\HasNoChildren", eingang),
            ("Entw&APw-rfe", "\\HasNoChildren \\Drafts", {}),
            ("Gesendete Objekte", "\\HasNoChildren \\Sent", {
                401: Mail(an, "Re: Logo-Entwurf", text("Anbei zwei Entwürfe."), 24, an="becker@example.net", mid="logo-2@mueller-design.de")}),
            ("Sent", "\\HasNoChildren", {}),
            ("Papierkorb", "\\HasNoChildren \\Trash", {}),
            ("Spam", "\\HasNoChildren \\Junk", {}),
            ("Archiv", "\\HasNoChildren \\Archive", {}),
            ("Rechnungen", "\\HasChildren", {}),
            ("Rechnungen/2026", "\\HasNoChildren", {601: Mail("IONOS <rechnung@ionos.example>", "Ihre Rechnung 2026-10", rechnung_ionos(), 700, an=an, gelesen=False)}),
            ("B&APw-ro", "\\HasNoChildren", {}),
        ],
    }


KONTEN = {"anna@gmail.com": gmail(), "anna@mueller-design.de": ionos()}
GUELTIG = {}  # (Konto, Ordner) -> UIDVALIDITY, sonst 7
VOR_ANMELDUNG = "IMAP4rev1 SASL-IR LOGIN-REFERRALS ID ENABLE IDLE LITERAL+ AUTH=PLAIN AUTH=LOGIN"


def woerter(s):
    """Ein Befehl in Wörter: Text in Anführungszeichen ohne sie, Klammern samt Inhalt als ein Wort, […] bleibt im Wort."""
    aus, i = [], 0
    while i < len(s):
        c = s[i]
        if c == " ": i += 1; continue
        if c == '"':
            j, w = i + 1, ""
            while j < len(s) and s[j] != '"':
                if s[j] == "\\": j += 1
                w += s[j]; j += 1
            aus.append(w); i = j + 1; continue
        if c == "(":
            tiefe, j = 0, i
            while j < len(s):
                if s[j] == "(": tiefe += 1
                elif s[j] == ")":
                    tiefe -= 1
                    if tiefe == 0: break
                j += 1
            aus.append(s[i:j + 1]); i = j + 1; continue
        j, tiefe = i, 0
        while j < len(s) and (tiefe > 0 or s[j] not in " ("):
            if s[j] == "[": tiefe += 1
            elif s[j] == "]": tiefe -= 1
            j += 1
        aus.append(s[i:j]); i = j
    return aus


def menge(text, alle):
    uids = set()
    for teil in text.split(","):
        if ":" in teil:
            a, b = teil.split(":")
            hoch = max(alle) if alle else 0
            a = hoch if a == "*" else int(a); b = hoch if b == "*" else int(b)
            uids.update(u for u in alle if min(a, b) <= u <= max(a, b))
        elif teil.isdigit():
            uids.add(int(teil))
    return sorted(u for u in uids if u in alle)


class Sitzung(socketserver.StreamRequestHandler):
    def senden(self, zeile):
        self.wfile.write(zeile if isinstance(zeile, bytes) else (zeile + "\r\n").encode()); self.wfile.flush()

    def befehl_lesen(self):
        """Eine Befehlszeile; eingebettete Daten ({n}) werden mit „+“ angefordert und als Text in Anführungszeichen eingesetzt."""
        zeile = self.rfile.readline()
        if not zeile: return None
        text = b""
        while True:
            m = re.search(rb"\{(\d+)(\+?)\}\r\n$", zeile)
            if not m:
                text += zeile; break
            text += zeile[:m.start()]
            if not m.group(2): self.senden("+ weiter")
            daten = self.rfile.read(int(m.group(1)))
            text += zitat(daten.decode("utf-8", "replace")).encode()
            zeile = self.rfile.readline()
        return text.decode("utf-8", "replace").rstrip("\r\n")

    def handle(self):
        self.senden("* OK [CAPABILITY %s] Schein-Postfach bereit" % VOR_ANMELDUNG)
        self.konto = None
        self.ordner = None
        self.schreibend = False
        while True:
            zeile = self.befehl_lesen()
            if zeile is None: return
            w = woerter(zeile)
            if len(w) < 2: self.senden("* BAD"); continue
            tag, befehl, args = w[0], w[1].upper(), w[2:]
            try:
                with SPERRE:
                    weiter = self.ausfuehren(tag, befehl, args, zeile)
                if weiter is False: return
            except Exception as fehler:  # ein Fehler im Schein-Server soll den Test nicht hängen lassen
                self.senden("%s BAD Schein-Server: %s" % (tag, fehler))

    # Daten des angemeldeten Postfachs

    def k(self): return KONTEN[self.konto]
    def gmail(self): return self.k()["art"] == "gmail"
    def ordnerliste(self): return self.k()["ordner"]

    def mails(self, name):
        """Die Mails eines Ordners als {uid: Mail}; bei Gmail eine Ansicht auf alle Nachrichten."""
        for n, _, m in self.ordnerliste():
            if n != name or m is None: continue
            if callable(m): return {u: x for u, x in self.k()["nachrichten"].items() if m(x)}
            return m
        return None

    def naechste_uid(self, name):
        if self.gmail(): return max(self.k()["nachrichten"]) + 1
        nxt = self.k().setdefault("uidnext", {})
        if name not in nxt: nxt[name] = max(list(self.mails(name).keys()) + [0]) + 1
        return nxt[name]

    def ablegen(self, name, mail):
        """Eine Nachricht in einen Ordner (APPEND, COPY, Zustellung); gibt ihre UID."""
        uid = self.naechste_uid(name)
        if self.gmail():
            label = GMAIL_LABEL.get(name, name)
            if label: mail.labels.add(label)
            self.k()["nachrichten"][uid] = mail
        else:
            self.mails(name)[uid] = mail
            self.k()["uidnext"][name] = uid + 1
        return uid

    def gueltig(self, name): return GUELTIG.get((self.konto, name), 7)

    def ausfuehren(self, tag, befehl, args, zeile):
        if befehl == "LOGOUT":
            self.senden("* BYE"); self.senden("%s OK" % tag); return False
        if befehl == "CAPABILITY":
            self.senden("* CAPABILITY " + (self.k()["faehig"] if self.konto else VOR_ANMELDUNG)); self.senden("%s OK" % tag); return
        if befehl == "NOOP":
            self.senden("%s OK" % tag); return
        if befehl == "LOGIN":
            if len(args) == 2 and args[0] in KONTEN and KONTEN[args[0]]["passwort"] == args[1]:
                self.konto = args[0]; self.senden("%s OK angemeldet" % tag)
            else:
                self.senden("%s NO [AUTHENTICATIONFAILED] Invalid credentials (Failure)" % tag)
            return
        if not self.konto:
            self.senden("%s BAD erst anmelden" % tag); return
        if befehl == "XSCHEIN" and len(args) == 2 and args[0].upper() == "UIDVALIDITY":
            GUELTIG[(self.konto, args[1])] = self.gueltig(args[1]) + 1
            self.senden("%s OK UIDVALIDITY jetzt %d" % (tag, GUELTIG[(self.konto, args[1])])); return
        if befehl == "LIST":
            mit_status = "RETURN" in [a.upper() for a in args]
            if mit_status and "LIST-STATUS" not in self.k()["faehig"]:
                self.senden("%s BAD LIST-STATUS kann dieses Postfach nicht" % tag); return
            for name, attr, m in self.ordnerliste():
                if name == "B&APw-ro":
                    self.senden(('* LIST (%s) "/" {%d}\r\n%s' % (attr, len(name), name)).encode() + b"\r\n")
                else:
                    self.senden('* LIST (%s) "/" %s' % (attr, name if name == "INBOX" else zitat(name)))
                if mit_status and m is not None:
                    v = self.mails(name)
                    self.senden("* STATUS %s (MESSAGES %d UNSEEN %d)" % (zitat(name), len(v), sum(1 for x in v.values() if "\\Seen" not in x.flags)))
            self.senden("%s OK LIST fertig" % tag); return
        if befehl == "STATUS" and args and args[0] == "Steuer &- Belege":
            self.senden("%s NO [UNAVAILABLE] Zählen geht gerade nicht" % tag); return
        if befehl == "STATUS":
            m = self.mails(args[0])
            if m is None: self.senden("%s NO kein solcher Ordner" % tag); return
            felder = args[1].upper() if len(args) > 1 else ""
            teile = ["MESSAGES %d" % len(m), "UNSEEN %d" % sum(1 for x in m.values() if "\\Seen" not in x.flags)]
            if "UIDNEXT" in felder: teile.append("UIDNEXT %d" % self.naechste_uid(args[0]))
            self.senden("* STATUS %s (%s)" % (zitat(args[0]), " ".join(teile)))
            self.senden("%s OK" % tag); return
        if befehl in ("SELECT", "EXAMINE"):
            m = self.mails(args[0])
            if m is None: self.senden("%s NO kein solcher Ordner" % tag); return
            self.ordner, self.schreibend = args[0], befehl == "SELECT"
            self.senden("* %d EXISTS" % len(m)); self.senden("* OK [UIDVALIDITY %d] UIDs gültig" % self.gueltig(args[0]))
            self.senden("%s OK [%s] %s fertig" % (tag, "READ-WRITE" if self.schreibend else "READ-ONLY", befehl)); return
        if befehl == "APPEND" and len(args) >= 2:
            if self.mails(args[0]) is None: self.senden("%s NO [TRYCREATE] kein solcher Ordner" % tag); return
            flags = args[1].strip("()").split() if len(args) == 3 else []
            if any(f not in ("\\Seen", "\\Draft", "\\Flagged") for f in flags):
                self.senden("%s BAD verboten: nur \\Seen, \\Draft, \\Flagged" % tag); return
            uid = self.ablegen(args[0], Mail.aus_roh(args[-1].encode("utf-8"), flags=flags))
            self.senden("%s OK %sAPPEND fertig" % (tag, "" if self.gmail() else "[APPENDUID %d %d] " % (self.gueltig(args[0]), uid))); return
        if befehl == "UID" and args:
            if self.ordner is None: self.senden("%s BAD erst einen Ordner öffnen" % tag); return
            m = self.mails(self.ordner)
            unter, rest = args[0].upper(), args[1:]
            if unter == "SEARCH": return self.suchen(tag, m, rest)
            if unter == "FETCH": return self.holen(tag, m, rest[0], " ".join(rest[1:]))
            if unter == "STORE": return self.speichern(tag, m, rest)
            if unter in ("COPY", "MOVE"): return self.kopieren(tag, m, rest, unter == "MOVE")
            if unter == "EXPUNGE": return self.tilgen(tag, m, rest)
        self.senden("%s BAD verboten: das brauchen S-054 bis S-062 nicht" % tag)

    def suchen(self, tag, m, k):
        if k and k[0].upper() == "CHARSET": k = k[2:]
        oben = [x.upper() for x in k]
        if oben == ["ALL"]:
            treffer = sorted(m)
        elif len(k) == 2 and oben[0] == "SINCE":
            seit = datetime.datetime.strptime(k[1], "%d-%b-%Y").replace(tzinfo=datetime.timezone.utc)
            treffer = [u for u in sorted(m) if m[u].datum >= seit - datetime.timedelta(days=1)]
        elif len(k) == 2 and oben[0] == "X-GM-MSGID" and self.gmail():
            treffer = [u for u in sorted(m) if 1784000000000000000 + u == int(k[1])]
        elif len(k) == 2 and oben[0] == "UID":
            treffer = menge(k[1], m)
        elif len(k) == 3 and oben[0] == "HEADER" and oben[1] == "MESSAGE-ID":
            treffer = [u for u in sorted(m) if m[u].feld("Message-ID").lower() == k[2].lower()]
        elif len(k) == 5 and oben[0] == "OR" and oben[1] == "FROM" and oben[3] == "SUBJECT":
            a, b = k[2].lower(), k[4].lower()
            treffer = [u for u in sorted(m) if a in dekodiert(m[u].feld("From")).lower() or b in dekodiert(m[u].feld("Subject")).lower()]
        else:
            self.senden("%s BAD Suche kennt der Schein-Server nicht" % tag); return
        self.senden("* SEARCH" + "".join(" %d" % u for u in treffer)); self.senden("%s OK SEARCH fertig" % tag)

    def holen(self, tag, m, satz, items):
        oben = items.upper()
        if re.search(r"BODY\[", oben) or re.search(r"\bRFC822\b(?!\.SIZE)", oben):
            self.senden("%s BAD verboten: nur BODY.PEEK, damit nichts als gelesen gilt" % tag); return
        if ("X-GM-THRID" in oben or "X-GM-MSGID" in oben) and not self.gmail():
            self.senden("%s BAD X-GM-THRID gibt es nur bei Gmail" % tag); return
        abschnitte = re.findall(r"BODY\.PEEK\[([^\]]*)\](?:<(\d+)\.(\d+)>)?", items, re.I)
        for seq, uid in enumerate(menge(satz, m), 1):
            mail = m[uid]
            teile = [b"UID %d" % uid]
            if "FLAGS" in oben: teile.append(("FLAGS (%s)" % " ".join(sorted(mail.flags))).encode())
            if "INTERNALDATE" in oben: teile.append(('INTERNALDATE "%s"' % mail.datum.strftime("%d-%b-%Y %H:%M:%S +0000")).encode())
            if "RFC822.SIZE" in oben: teile.append(b"RFC822.SIZE %d" % len(mail.roh()))
            if "BODYSTRUCTURE" in oben: teile.append(b"BODYSTRUCTURE " + mail.teil.struktur().encode())
            if "X-GM-THRID" in oben: teile.append(b"X-GM-THRID " + (mail.faden or str(uid)).encode())
            if "X-GM-MSGID" in oben: teile.append(b"X-GM-MSGID %d" % (1784000000000000000 + uid))
            for abschnitt, anfang, laenge in abschnitte:
                a = abschnitt.upper()
                if a == "": daten = mail.roh()
                elif a == "HEADER": daten = mail.kopf()
                elif a == "TEXT": daten = mail.teil.koerper()
                elif a.startswith("HEADER.FIELDS"):
                    namen = [n.lower() for n in re.findall(r"[A-Z0-9-]+", a[len("HEADER.FIELDS"):])]
                    zeilen, an = [], False
                    for z in mail.kopf().split(b"\r\n"):
                        if not z: continue
                        if z[:1] in (b" ", b"\t"):
                            if an: zeilen.append(z)
                            continue
                        an = z.split(b":")[0].decode().lower() in namen
                        if an: zeilen.append(z)
                    daten = b"".join(z + b"\r\n" for z in zeilen) + b"\r\n"
                else:
                    t = mail.teil.finden(abschnitt)
                    daten = t.koerper() if t else b""
                name = "BODY[%s]" % abschnitt
                if anfang:
                    daten = daten[int(anfang):int(anfang) + int(laenge)]; name += "<%s>" % anfang
                teile.append(("%s {%d}\r\n" % (name, len(daten))).encode() + daten)
            self.senden(b"* %d FETCH (" % seq + b" ".join(teile) + b")\r\n")
        self.senden("%s OK FETCH fertig" % tag)

    def speichern(self, tag, m, k):
        if not self.schreibend:
            self.senden("%s NO [READ-ONLY] der Ordner ist nur lesend offen" % tag); return
        if len(k) != 3 or k[1][0] not in "+-":
            self.senden("%s BAD verboten: nur +FLAGS, -FLAGS, ±X-GM-LABELS" % tag); return
        art = k[1].upper()[1:]
        if art in ("X-GM-LABELS", "X-GM-LABELS.SILENT"):
            if not self.gmail(): self.senden("%s BAD X-GM-LABELS gibt es nur bei Gmail" % tag); return
            labels = woerter(k[2].strip("()"))
            for uid in menge(k[0], m):
                (m[uid].labels.update if k[1][0] == "+" else m[uid].labels.difference_update)(labels)
            self.senden("%s OK STORE fertig" % tag); return
        if art not in ("FLAGS", "FLAGS.SILENT"):
            self.senden("%s BAD verboten: nur +FLAGS oder -FLAGS" % tag); return
        flags = k[2].strip("()").split()
        erlaubt = ("\\Seen", "\\Flagged", "\\Draft") + (() if self.gmail() else ("\\Deleted",))
        if not flags or any(f not in erlaubt for f in flags):
            self.senden("%s BAD verboten: %s" % (tag, "Gmail löscht nie mit \\Deleted" if "\\Deleted" in flags else "nur " + ", ".join(erlaubt))); return
        for seq, uid in enumerate(menge(k[0], m), 1):
            for f in flags:
                (m[uid].flags.add if k[1][0] == "+" else m[uid].flags.discard)(f)
            if "SILENT" not in art:
                self.senden("* %d FETCH (UID %d FLAGS (%s))" % (seq, uid, " ".join(sorted(m[uid].flags))))
        self.senden("%s OK STORE fertig" % tag)

    def kopieren(self, tag, m, k, verschieben):
        if not self.schreibend:
            self.senden("%s NO [READ-ONLY] der Ordner ist nur lesend offen" % tag); return
        if len(k) != 2: self.senden("%s BAD UID %s braucht Menge und Ziel" % (tag, "MOVE" if verschieben else "COPY")); return
        if verschieben and "MOVE" not in self.k()["faehig"]: self.senden("%s BAD MOVE kann dieses Postfach nicht" % tag); return
        ziel = k[1]
        if self.mails(ziel) is None: self.senden("%s NO [TRYCREATE] kein solcher Ordner" % tag); return
        uids = menge(k[0], m)
        if self.gmail():
            for uid in uids:
                label = GMAIL_LABEL.get(ziel, ziel)
                if label == "\\Trash": m[uid].labels = {"\\Trash"}
                elif label == "\\Spam": m[uid].labels = {"\\Spam"}
                elif label: m[uid].labels.add(label)
            self.senden("%s OK COPY fertig" % tag); return
        neu = []
        for uid in uids:
            alt = m[uid]
            kopie = alt if verschieben else Mail.__new__(Mail)
            if not verschieben:
                kopie.__dict__.update(alt.__dict__); kopie.flags = set(alt.flags); kopie.labels = set(alt.labels)
            neu.append(self.ablegen(ziel, kopie))
        info = "[COPYUID %d %s %s]" % (self.gueltig(ziel), ",".join(map(str, uids)), ",".join(map(str, neu)))
        if verschieben:
            self.senden("* OK %s verschoben" % info)
            folge = sorted(m)
            for uid in sorted(uids, reverse=True):
                self.senden("* %d EXPUNGE" % (folge.index(uid) + 1))
                del m[uid]
            self.senden("%s OK MOVE fertig" % tag)
        else:
            self.senden("%s OK %s COPY fertig" % (tag, info))

    def tilgen(self, tag, m, k):
        if self.gmail(): self.senden("%s BAD Gmail: nie EXPUNGE" % tag); return
        if not self.schreibend or len(k) != 1: self.senden("%s BAD UID EXPUNGE braucht eine Menge" % tag); return
        folge = sorted(m)
        for uid in sorted(menge(k[0], m), reverse=True):
            if "\\Deleted" in m[uid].flags:
                self.senden("* %d EXPUNGE" % (folge.index(uid) + 1))
                del m[uid]
        self.senden("%s OK EXPUNGE fertig" % tag)


ABLAGE = None  # Ordner für gesendete Nachrichten (.eml und .json), aus dem Aufruf


class Versand(socketserver.StreamRequestHandler):
    """SMTP: anmelden, Umschlag, DATA; die Nachricht wird abgelegt und an die Schein-Postfächer zugestellt, nie nach außen."""
    def senden(self, zeile):
        self.wfile.write((zeile + "\r\n").encode()); self.wfile.flush()

    def handle(self):
        self.senden("220 schein-smtp ESMTP bereit")
        benutzer, von, an = None, None, []
        while True:
            roh = self.rfile.readline()
            if not roh: return
            zeile = roh.decode("utf-8", "replace").rstrip("\r\n")
            oben = zeile.upper()
            if oben.startswith("EHLO") or oben.startswith("HELO"):
                self.senden("250-schein-smtp"); self.senden("250-AUTH PLAIN LOGIN"); self.senden("250-SIZE 35882577"); self.senden("250 8BITMIME")
            elif oben.startswith("AUTH PLAIN "):
                try:
                    _, b, passwort = base64.b64decode(zeile[11:]).decode("utf-8").split("\0")
                except Exception:
                    self.senden("501 5.5.2 kaputt"); continue
                if b in KONTEN and KONTEN[b]["passwort"] == passwort:
                    benutzer = b; self.senden("235 2.7.0 Accepted")
                else:
                    self.senden("535 5.7.8 Username and Password not accepted")
            elif oben.startswith("MAIL FROM:"):
                if not benutzer: self.senden("530 5.7.0 Authentication required"); continue
                adresse = zeile[10:].strip().strip("<>")
                # IONOS nimmt seit 29.01.2024 nur Absender derselben Domain (docs/research/email.md §9).
                if KONTEN[benutzer]["art"] == "ionos" and adresse.split("@")[-1].lower() != benutzer.split("@")[-1].lower():
                    self.senden("550 5.7.1 Absender nicht erlaubt"); continue
                von, an = adresse, []
                self.senden("250 2.1.0 OK")
            elif oben.startswith("RCPT TO:"):
                if von is None: self.senden("503 5.5.1 erst MAIL FROM"); continue
                an.append(zeile[8:].strip().strip("<>")); self.senden("250 2.1.5 OK")
            elif oben == "DATA":
                if not an: self.senden("503 5.5.1 erst RCPT TO"); continue
                self.senden("354 Go ahead")
                teile = []
                while True:
                    z = self.rfile.readline()
                    if not z or z == b".\r\n": break
                    teile.append(z[1:] if z.startswith(b"..") else z)
                daten = b"".join(teile)
                with SPERRE:
                    zustellen(benutzer, von, an, daten)
                # Nur für Prüfungen: ein Server, der nach „250“ die Leitung trennt, oder nach dem „.“ nicht mehr antwortet.
                if b"Subject: Schein: keine Antwort nach dem Punkt" in daten:
                    import time; time.sleep(8); return
                self.senden("250 2.0.0 OK gesendet (Schein)")
                if b"Subject: Schein: Verbindung nach 250 trennen" in daten: return
                von, an = None, []
            elif oben.startswith("QUIT"):
                self.senden("221 2.0.0 Bye"); return
            elif oben.startswith("RSET"):
                von, an = None, []; self.senden("250 OK")
            else:
                self.senden("502 5.5.1 kennt der Schein-Server nicht")


def zustellen(benutzer, von, an, daten):
    """Ablegen (.eml und .json), an Schein-Postfächer in den Eingang, bei Gmail dazu in „Gesendet“."""
    if ABLAGE:
        os.makedirs(ABLAGE, exist_ok=True)
        n = len([f for f in os.listdir(ABLAGE) if f.endswith(".eml")]) + 1
        with open(os.path.join(ABLAGE, "%03d.eml" % n), "wb") as f: f.write(daten)
        with open(os.path.join(ABLAGE, "%03d.json" % n), "w") as f: json.dump({"konto": benutzer, "von": von, "an": an}, f)
    sitz = Sitzung.__new__(Sitzung)
    for ziel in set(a.lower() for a in an):
        if ziel in KONTEN:
            sitz.konto = ziel
            sitz.ablegen("INBOX", Mail.aus_roh(daten))
    if KONTEN[benutzer]["art"] == "gmail":
        sitz.konto = benutzer
        sitz.ablegen("[Gmail]/Gesendet", Mail.aus_roh(daten, flags=["\\Seen"]))


socketserver.ThreadingTCPServer.allow_reuse_address = True
socketserver.ThreadingTCPServer.daemon_threads = True
imap = socketserver.ThreadingTCPServer(("127.0.0.1", 0), Sitzung)
smtp = socketserver.ThreadingTCPServer(("127.0.0.1", 0), Versand)
threading.Thread(target=smtp.serve_forever, daemon=True).start()
ABLAGE = sys.argv[1] + ".smtp"
with open(sys.argv[1] + ".neu", "w") as f:
    f.write("%d,%d" % (imap.server_address[1], smtp.server_address[1]))
import os
os.replace(sys.argv[1] + ".neu", sys.argv[1])
imap.serve_forever()
