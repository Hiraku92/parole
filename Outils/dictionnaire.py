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

with open(sortie, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lignes) + "\n")
print(len(lignes), "mots écrits dans", sortie)
