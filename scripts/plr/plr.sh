#!/bin/bash

# Chemins de configuration
SD_PATH="/home/mks/printer_data/gcodes/.plr"
CONFIG_FILE="/home/mks/printer_data/config/saved_variables.cfg"

# Lecture des variables sauvegardées
BED_TEMP=$(awk -F " = " '/^bed_temp/ {gsub(/'\''/, "", $2); print $2}' $CONFIG_FILE)
GCODE_LINES=$(awk -F " = " '/^gcode_lines/ {gsub(/'\''/, "", $2); print $2}' $CONFIG_FILE)
CHAMBER_TEMP=$(awk -F " = " '/^hot_temp/ {gsub(/'\''/, "", $2); print $2}' $CONFIG_FILE)
EXTRUDER_TEMP=$(awk -F " = " '/^print_temp/ {gsub(/'\''/, "", $2); print $2}' $CONFIG_FILE)
FILE_PATH=$(awk -F " = " '/^file_path/ {gsub(/'\''/, "", $2); print $2}' $CONFIG_FILE | tr -d '"')

echo ""
echo "Running Power Loss Recovery"
echo "GCODE_LINES:   $GCODE_LINES"
echo "EXTRUDER_TEMP: $EXTRUDER_TEMP"
echo "BED_TEMP:      $BED_TEMP"
echo "CHAMBER_TEMP:  $CHAMBER_TEMP"
echo "FILE_PATH:     $FILE_PATH"

mkdir -p "$SD_PATH"
rm -f "$SD_PATH/plr.gcode"

# ---------------------------------------------------------------
# Résolution du fichier gcode de l'impression interrompue
# Priorité 1 : le chemin exact sauvegardé (fichier dans le cache)
# Priorité 2 : même nom de fichier dans le dossier principal des gcodes
# Priorité 3 : n'importe quel gcode dans le cache (comportement original)
# ---------------------------------------------------------------
GCODE_PATH=""
LAST_FILE=$(basename "$FILE_PATH")

if [ -n "$FILE_PATH" ] && [ -f "$FILE_PATH" ]; then
    GCODE_PATH="$FILE_PATH"
    echo "Using saved file path: $GCODE_PATH"
elif [ -n "$LAST_FILE" ]; then
    GCODE_PATH=$(find /home/mks/printer_data/gcodes/ -maxdepth 1 -name "$LAST_FILE" -print -quit 2>/dev/null)
    if [ -n "$GCODE_PATH" ]; then
        echo "Found original file in gcodes dir: $GCODE_PATH"
    else
        echo "WARNING: Could not find '$LAST_FILE', falling back to cache search"
        GCODE_PATH=$(find /home/mks/printer_data/gcodes/.cache/ -maxdepth 1 -name "*.gcode" -print -quit 2>/dev/null)
    fi
else
    echo "WARNING: No file_path saved, searching cache"
    GCODE_PATH=$(find /home/mks/printer_data/gcodes/.cache/ -maxdepth 1 -name "*.gcode" -print -quit 2>/dev/null)
fi

if [ -z "$GCODE_PATH" ] || [ ! -f "$GCODE_PATH" ]; then
    echo "ERROR: Cannot find the interrupted print gcode file. Aborting PLR."
    exit 1
fi

echo "Using gcode file: $GCODE_PATH"

cat "${GCODE_PATH}" > /tmp/plrtmpA.$$
num_lines=$(($GCODE_LINES - 1))
content=$(head -n $num_lines /tmp/plrtmpA.$$)
isInFile=$(cat /tmp/plrtmpA.$$ | grep -c "thumbnail")
z_position=$(echo "$content" | sed -n '/;Z:/s/.*;Z:\([0-9.]*\).*/\1/p' | tail -n 1)
if [ -z "$z_position" ]; then
    z_position=$(echo "$content" | sed -n '/; Z_HEIGHT: /s/.*;\x20Z_HEIGHT:\x20\([0-9.]*\).*/\1/p' | tail -n 1)
fi

echo "Resume Z position: $z_position"

# Thumbnails
if [ $isInFile -ne 0 ]; then
    sed -i '1s/^/;start copy\n/' /tmp/plrtmpA.$$
    sed -n '/;start copy/, /thumbnail end/ p' < /tmp/plrtmpA.$$ > ${SD_PATH}/plr.gcode
    echo ';' >> ${SD_PATH}/plr.gcode
    echo '' >> ${SD_PATH}/plr.gcode
fi

# ---------------------------------------------------------------
# Séquence PLR compatible Beacon :
# SET_KINEMATIC_POSITION établit une référence Z fictive égale
# à la position gcode sauvegardée. Le décalage physique de 0.07mm
# introduit par _APPLY_NOZZLE_OFFSET est préservé automatiquement
# car la différence physique/cinématique reste constante pour tous
# les mouvements qui suivent.
# ---------------------------------------------------------------
echo "SET_KINEMATIC_POSITION Z="${z_position} >> ${SD_PATH}/plr.gcode

# Préchauffage (M109 attend, M140 démarre le lit sans attendre)
echo 'M109 S'${EXTRUDER_TEMP} >> ${SD_PATH}/plr.gcode
echo 'M140 S'${BED_TEMP} >> ${SD_PATH}/plr.gcode

# Lever Z de sécurité et homing X/Y
echo 'G91' >> ${SD_PATH}/plr.gcode
echo 'G1 Z5' >> ${SD_PATH}/plr.gcode
echo 'G90' >> ${SD_PATH}/plr.gcode
echo 'G28 X Y' >> ${SD_PATH}/plr.gcode

# Nettoyage buse
echo 'CLEAR_NOZZLE_PLR hotend='${EXTRUDER_TEMP} >> ${SD_PATH}/plr.gcode

# Attente températures
echo 'M190 S'${BED_TEMP} >> ${SD_PATH}/plr.gcode
echo 'M191 S'${CHAMBER_TEMP} >> ${SD_PATH}/plr.gcode

# Restauration ventilateurs
echo "$content" | sed -n '1,'${num_lines}' {/M106/ p}' >> ${SD_PATH}/plr.gcode

# Retour à la position d'impression
echo 'G90' >> ${SD_PATH}/plr.gcode
echo "G1 Z"${z_position} >> ${SD_PATH}/plr.gcode

# Mode extrusion (absolu ou relatif)
cat /tmp/plrtmpA.$$ | sed -rn '1,'${num_lines}' {/(M83|M82)/ p}' | tail -n 1 >> ${SD_PATH}/plr.gcode

echo 'ENABLE_ALL_SENSOR' >> ${SD_PATH}/plr.gcode
echo 'G1 F6000' >> ${SD_PATH}/plr.gcode

# Suite du gcode depuis la ligne interrompue
cat /tmp/plrtmpA.$$ | sed -e '1,'${num_lines}' d' >> ${SD_PATH}/plr.gcode

/bin/sleep 3
rm -f /tmp/plrtmpA.$$
