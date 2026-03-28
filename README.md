# Qidi Plus4 — Configuration Beacon3D + QidiBox

Configuration Klipper pour **Qidi Plus4** avec :
- **Beacon3D RevH** (sonde eddy current, homing contact + proximité)
- **QidiBox** (système multicouleur type AMS, 4 emplacements)

---

## Corrections appliquées

### 1. Crash MCU:BEACON — `Got EOF when reading from device`

**Symptôme** : L'imprimante crashe aléatoirement avec l'erreur `Lost communication with MCU 'beacon'` pendant l'impression ou les changements de filament.

**Cause** : Le hub USB auquel est connecté le Beacon était configuré en `power/control=auto` avec `autosuspend=0`, ce qui pouvait couper l'alimentation USB sans préavis.

**Fix** : Règle udev permanente dans [`udev/99-usb-beacon.rules`](udev/99-usb-beacon.rules).

Installation :
```bash
sudo cp udev/99-usb-beacon.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger
```

Vérification :
```bash
cat /sys/bus/usb/devices/2-1.4/power/control   # doit afficher: on
cat /sys/bus/usb/devices/2-1/power/control      # doit afficher: on
```

---

### 2. Reprise après coupure de courant (PLR) — ne fonctionnait pas avec Beacon

**Symptôme** : La reprise d'impression après coupure de courant échouait avec Beacon, mais fonctionnait sans.

**Causes identifiées** :
1. Le script PLR utilisait n'importe quel fichier `.gcode` dans le cache — si une autre impression avait été lancée entre-temps, il utilisait le mauvais fichier
2. `G28 X` était exécuté deux fois (redondant)
3. `M104` était redondant après `M109`
4. Le crash du Beacon pendant la procédure de nettoyage buse (`CLEAR_NOZZLE_PLR`) en raison de l'instabilité USB (corrigée par le fix #1)

**Note Z** : La correction Z de 0.07mm introduite par `_APPLY_NOZZLE_OFFSET` est préservée automatiquement par `SET_KINEMATIC_POSITION` — aucune modification de la logique Z n'était nécessaire.

**Fix** : Script [`scripts/plr/plr.sh`](scripts/plr/plr.sh).

Installation :
```bash
cp scripts/plr/plr.sh /home/mks/scripts/plr/plr.sh
chmod +x /home/mks/scripts/plr/plr.sh
```

---

## Hardware recommandé

- **Ferrite snap-on 5mm** sur le câble USB du Beacon (filtrage EMI des moteurs pas-à-pas)
- Câble USB routé avec jeu suffisant en position Y maximale (Y≈324mm)

---

## Structure du repo

```
udev/
  99-usb-beacon.rules     Règle udev anti-autosuspend USB
scripts/
  plr/
    plr.sh                Script de reprise après coupure de courant
klipper_config/
  printer.cfg             Configuration principale Klipper
  gcode_macro.cfg         Macros Klipper (homing Beacon, PLR, PRINT_START...)
```
