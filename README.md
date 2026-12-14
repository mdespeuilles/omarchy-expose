# Exposé : Mission Control pour Omarchy

Plugin du shell Omarchy (`mdespeuilles.expose`) qui affiche toutes les fenêtres ouvertes en miniatures live, comme Mission Control sur macOS, sur le fond d'écran courant (légèrement assombri). Avec un fond vidéo, il retombe sur la couleur de fond du thème.

## Ouvrir l'Exposé

- **Icône dans la barre** : clic gauche pour l'Exposé, clic droit pour les réglages.
- **Raccourci clavier** : `SUPER + E` par défaut.
- **En ligne de commande** : `omarchy-shell shell toggle mdespeuilles.expose '{"scope":"workspace"}'`. Le `scope` vaut `all` (par défaut) ou `workspace`.

## Réglages : changer le raccourci

Ouvrez les réglages par un clic droit sur l'icône, par la roue dentée en haut à droite de l'Exposé, ou avec `omarchy-shell shell toggle mdespeuilles.expose '{"view":"settings"}'`.

Cliquez sur le cadre (ou sur « Modifier »), puis appuyez sur la combinaison voulue. Pendant la saisie, les raccourcis Hyprland sont suspendus : une combinaison déjà prise est signalée (« Déjà utilisé par… ») au lieu de se déclencher. Il faut au moins Super, Ctrl ou Alt, sauf pour les touches F. Les chiffres et la ponctuation sont enregistrés par code de touche (`code:13`), ce qui marche en AZERTY.

Le raccourci est écrit dans `~/.config/hypr/bindings.lua`, avec une copie de l'ancien fichier dans `bindings.lua.bak.expose`, et Hyprland le recharge aussitôt :

```lua
-- Exposé (Mission Control) · Super + E
o.bind("SUPER + E", "Exposé", { panel = "mdespeuilles.expose" })
```

## Dans l'Exposé

| Action | Effet |
|---|---|
| Clic sur une miniature, ou Entrée | Aller à la fenêtre (en changeant d'espace si besoin) |
| Flèches / survol | Déplacer la sélection |
| Taper du texte | Filtrer par titre ou par application |
| Tab / Maj+Tab, ou clic sur une puce | Passer d'un espace à l'autre (Toutes, Espace 1…) |
| Clic molette, bouton ×, ou Suppr | Fermer la fenêtre |
| Échap, ou clic dans le vide | Vider le filtre, puis fermer |

## Installation et mise à jour

```bash
git clone https://github.com/mdespeuilles/omarchy-expose.git
cd omarchy-expose
./install.sh                     # copie le plugin et met l'icône dans la barre
./install.sh --bind "SUPER + E"  # ajoute aussi le raccourci
omarchy restart shell            # nécessaire après une mise à jour (plugin keepLoaded)
```

Le shell ne suit pas les liens symboliques, donc le plugin est copié dans `~/.config/omarchy/plugins/mdespeuilles.expose/`.

## Développement

- `ExposeModel.js` contient la logique pure (liste des fenêtres, filtre, grille, navigation). Tests : `node tests/model.test.js`.
- `Expose.qml` est l'overlay, `WindowCard.qml` une miniature (Quickshell `ScreencopyView`), `BarWidget.qml` l'icône de la barre et `SettingsDialog.qml` la modale de réglages.
- `Shortcut.js` convertit une touche Qt en raccourci Hyprland et détecte les conflits ; `shortcut.sh` lit et écrit `bindings.lua`. Tests : `node tests/shortcut.test.js`.
- Diagnostic : `omarchy-shell shell call mdespeuilles.expose debugWindows ""` (l'overlay doit avoir été ouvert une fois).

## Licence

MIT, voir [LICENSE](LICENSE).
