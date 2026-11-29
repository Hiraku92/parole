"""Prépare le dictionnaire du clavier à partir de FrequencyWords (hermitdave, contenu CC-BY-SA 4.0).

Usage : python dictionnaire.py fr_50k.txt Clavier/Ressources/fr.txt
Garde les mots faits de lettres (accents compris) et de tirets, avec leur fréquence.
"""
import re
import sys

source, sortie = sys.argv[1], sys.argv[2]
mot_valide = re.compile(r"^[a-zàâäæçéèêëîïôœöùûüÿ]+(-[a-zàâäæçéèêëîïôœöùûüÿ]+)*$")
vus = set()
lignes = []
with open(source, encoding="utf-8") as f:
    for ligne in f:
        parties = ligne.split()
        if len(parties) != 2:
            continue
        mot, freq = parties[0].lower(), parties[1]
        if not mot_valide.match(mot) or mot in vus:
            continue
        if len(mot) == 1 and mot not in ("a", "à", "y", "ô"):
            continue
        vus.add(mot)
        lignes.append(f"{mot}\t{freq}")
# Les sous-titres contiennent des fautes courantes (« ca », « etait ») : un mot sans accent est retiré
# quand sa version accentuée est au moins 10 fois plus fréquente.
import unicodedata


def plier(m):
    return "".join(c for c in unicodedata.normalize("NFD", m) if unicodedata.category(c) != "Mn")


meilleure = {}
for l in lignes:
    m, fr = l.split("\t")
    p = plier(m)
    if m != p and int(fr) > meilleure.get(p, 0):
        meilleure[p] = int(fr)
lignes = [l for l in lignes if not (l.split("\t")[0] == plier(l.split("\t")[0])
                                     and meilleure.get(l.split("\t")[0], 0) > 10 * int(l.split("\t")[1]))]

# Fautes d'apostrophe fréquentes dans les sous-titres (le clavier les corrigera en « j'ai », « c'est »…).
BLOQUES = {
    "jai", "cest", "jen", "jaime", "quil", "quils", "quelles-", "lai", "tai", "sest", "cetait", "jetais",
    "jarrive", "mavez", "maime", "taime", "laime", "nimporte", "quon", "jusqua", "aujourdhui", "quelquun",
    "jespere", "jy", "jsuis", "jvais", "jsais", "chui", "taurais", "jaurais", "javais", "navait", "netait",
    "darriver", "dabord", "daccord", "lhomme", "lheure", "lamour", "letat", "lequipe", "jentends", "jattends",
    "jaimerais", "jadore", "jarrete", "jessaie", "jaimais", "sil", "sils", "quelquechose", "parceque",
}
freq = {l.split("\t")[0]: int(l.split("\t")[1]) for l in lignes}


def faute_de_double(m):
    """« appeller » quand « appeler » est 10 fois plus fréquent, et l'inverse."""
    n = freq[m]
    for i in range(len(m) - 1):
        if m[i] == m[i + 1] and freq.get(m[:i] + m[i + 1:], 0) > 10 * n:
            return True
    for i in range(len(m)):
        if freq.get(m[:i + 1] + m[i] + m[i + 1:], 0) > 10 * n:
            return True
    return False


lignes = [l for l in lignes if l.split("\t")[0] not in BLOQUES and not faute_de_double(l.split("\t")[0])]

with open(sortie, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lignes) + "\n")
print(len(lignes), "mots écrits dans", sortie)
