"""European vs Brazilian Portuguese markers in speech (shared by discover_creators.py and discover_tiktok.py)."""
import re

PT = [r"\b(estou|estás|está|estamos|estão|estava|estavas|estavam|esteve|ando|andas|anda|andamos|andam|continua|fico|fica|ficamos)\s+a\s+[a-zà-ú]+(ar|er|ir|or)\b",
      r"\b(fixe|fixes|miúd[oa]s?|rapariga|raparigas|telemóve[il]s?|autocarro|comboio|pequeno-almoço|gajo|gaja|gajos|bué|giro|gira|porreiro|chávena|frigorífico|casa de banho|sumo|propinas)\b",
      r"\b(tu|contigo|teu|tua|tens|estás|vais|queres|podes|sabes|fizeste|disseste)\b"]
# Only words Portugal doesn't use: "cara", "legal", "valeu", "você"... are everyday European Portuguese too.
BR = [r"\b(estou|está|estamos|estão|estava|estavam|tô|tá|tava)\s+[a-zà-ú]+ndo\b",
      r"\b(né|galera|celular|ônibus|onibus|moleque|bacana|tipo assim|garoto|garota|banheiro|café da manhã|geladeira|xícara|cê)\b"]
WEIGHTS = [3, 2, 1]


def score(text):
    t = text.lower()
    pt = sum(w * len(re.findall(rx, t)) for rx, w in zip(PT, WEIGHTS))  # zip stops at BR's 2 patterns below
    br = sum(w * len(re.findall(rx, t)) for rx, w in zip(BR, WEIGHTS))
    return pt, br
