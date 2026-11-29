"""Dessine l'icône de Parole (1024 x 1024) : fond dégradé indigo → rose, onde sonore blanche."""
import math
import sys
from PIL import Image, ImageDraw, ImageFilter

TAILLE = 1024
sortie = sys.argv[1]

# Fond : dégradé diagonal indigo → violet → rose
fond = Image.new("RGB", (TAILLE, TAILLE))
px = fond.load()
c1, c2, c3 = (64, 48, 196), (140, 70, 230), (236, 80, 150)
for y in range(TAILLE):
    for x in range(TAILLE):
        t = (x + y) / (2 * TAILLE)
        if t < 0.5:
            a, b, k = c1, c2, t / 0.5
        else:
            a, b, k = c2, c3, (t - 0.5) / 0.5
        px[x, y] = tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3))

# Halo lumineux en haut à gauche
halo = Image.new("L", (TAILLE, TAILLE), 0)
ImageDraw.Draw(halo).ellipse((80, 40, 700, 620), fill=110)
halo = halo.filter(ImageFilter.GaussianBlur(160))
fond = Image.composite(Image.new("RGB", (TAILLE, TAILLE), (255, 255, 255)), fond, halo)

# Onde : barres arrondies blanches, hauteur en cloche
calque = Image.new("RGBA", (TAILLE, TAILLE), (0, 0, 0, 0))
d = ImageDraw.Draw(calque)
hauteurs = [0.18, 0.32, 0.55, 0.42, 0.78, 0.6, 0.92, 0.6, 0.78, 0.42, 0.55, 0.32, 0.18]
largeur, ecart = 44, 26
total = len(hauteurs) * largeur + (len(hauteurs) - 1) * ecart
x0 = (TAILLE - total) / 2
for i, h in enumerate(hauteurs):
    hh = h * 560
    x = x0 + i * (largeur + ecart)
    d.rounded_rectangle((x, TAILLE / 2 - hh / 2, x + largeur, TAILLE / 2 + hh / 2), radius=largeur / 2, fill=(255, 255, 255, 245))

ombre = calque.split()[3].filter(ImageFilter.GaussianBlur(18))
fond.paste((40, 20, 110), (0, 12), ombre.point(lambda v: int(v * 0.35)))
fond.paste(calque, (0, 0), calque)
fond.save(sortie, "PNG")
print("icône écrite :", sortie)
