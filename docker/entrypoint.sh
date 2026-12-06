#!/bin/sh
set -e

# ============================================================
# CrowdSec Threat Map — Container Entrypoint v3.2.1
# ============================================================

log() { echo "[$(date '+%F %T')] $*"; }

log "🛡️  CrowdSec Threat Map startet..."
log "   Version: v3.2.1"

# ── Pflichtprüfungen ──
if [ -z "$SERVER_LAT" ] || [ "$SERVER_LAT" = "0.0" ]; then
    log "⚠️  SERVER_LAT nicht gesetzt! Bitte in docker-compose.yml eintragen."
fi
if [ -z "$SERVER_LON" ] || [ "$SERVER_LON" = "0.0" ]; then
    log "⚠️  SERVER_LON nicht gesetzt! Bitte in docker-compose.yml eintragen."
fi

# ── DB-Pfad prüfen ──
DB_FILE="${CROWDSEC_DB_PATH:-/crowdsec/data/crowdsec.db}"
if [ ! -f "$DB_FILE" ]; then
    log "❌ CrowdSec-Datenbank nicht gefunden: $DB_FILE"
    log "   Bitte volumes in docker-compose.yml prüfen!"
    log "   Erwartet: /crowdsec/data/crowdsec.db"
    exit 1
fi
log "✅ Datenbank gefunden: $DB_FILE"

# ── GeoLite2 prüfen ──
MMDB_FILE="${CROWDSEC_MMDB_PATH:-/crowdsec/data/GeoLite2-City.mmdb}"
if [ -f "$MMDB_FILE" ]; then
    log "✅ GeoLite2 gefunden: $MMDB_FILE (Stadtanzeige aktiv)"
else
    log "ℹ️  GeoLite2 nicht gefunden — Stadtanzeige deaktiviert"
fi

# ── Whitelist-Info ──
WL_ENABLED="${WHITELIST_ENABLED:-false}"
if [ "$WL_ENABLED" = "true" ]; then
    log "🛡️  Dynamische Whitelist: AKTIV (Interval: ${WHITELIST_INTERVAL:-900}s)"
else
    log "ℹ️  Dynamische Whitelist: deaktiviert"
fi

# ── Umgebungsvariablen exportieren (werden vom Exporter gelesen) ──
export CROWDSEC_DB_PATH="${CROWDSEC_DB_PATH:-/crowdsec/data/crowdsec.db}"
export CROWDSEC_MMDB_PATH="${CROWDSEC_MMDB_PATH:-/crowdsec/data/GeoLite2-City.mmdb}"
export SERVER_LAT="${SERVER_LAT:-0.0}"
export SERVER_LON="${SERVER_LON:-0.0}"
export SERVER_NAME="${SERVER_NAME:-MeinServer}"
export CACHE_TTL="${CACHE_TTL:-60}"
export DAYS_BACK="${DAYS_BACK:-365}"
export WHITELIST_ENABLED="${WHITELIST_ENABLED:-false}"
export WHITELIST_FILE="${WHITELIST_FILE:-/crowdsec/postoverflows/s01-whitelist/my-whitelist.yaml}"
export WHITELIST_INTERVAL="${WHITELIST_INTERVAL:-900}"

# ── CrowdSec Local API (Unban + Whitelist-Ban-Entfernung) ──
# Kein Docker-Socket mehr: Zugang über eine eigene CrowdSec-Maschine
# (cscli machines add selfthreatmap --password '…' -f /dev/null)
export CROWDSEC_LAPI_URL="${CROWDSEC_LAPI_URL:-http://crowdsec:8080}"
export CROWDSEC_LAPI_MACHINE_ID="${CROWDSEC_LAPI_MACHINE_ID:-}"
export CROWDSEC_LAPI_PASSWORD="${CROWDSEC_LAPI_PASSWORD:-}"
if [ -n "$CROWDSEC_LAPI_MACHINE_ID" ] && [ -n "$CROWDSEC_LAPI_PASSWORD" ]; then
    log "🔑 CrowdSec-LAPI: $CROWDSEC_LAPI_URL (Maschine: $CROWDSEC_LAPI_MACHINE_ID)"
else
    log "⚠️  CrowdSec-LAPI-Zugang fehlt (CROWDSEC_LAPI_MACHINE_ID / CROWDSEC_LAPI_PASSWORD) — Unban deaktiviert"
fi

# ── Login + 2FA (Auth) ──
# Konto + 2FA werden beim ersten Aufruf im Browser eingerichtet und in
# CONFIG_DIR/auth.json gespeichert (persistentes /config-Volume!).
export AUTH_ENABLED="${AUTH_ENABLED:-true}"
export CONFIG_DIR="${CONFIG_DIR:-/config}"
export SESSION_TTL="${SESSION_TTL:-86400}"
export COOKIE_SECURE="${COOKIE_SECURE:-false}"
export LOGIN_MAX_FAILS="${LOGIN_MAX_FAILS:-5}"
export LOGIN_LOCKOUT_SECONDS="${LOGIN_LOCKOUT_SECONDS:-900}"
# Exporter bindet nur lokal; nginx proxied nach aussen
export LISTEN_HOST="${LISTEN_HOST:-127.0.0.1}"

# Config-Verzeichnis anlegen (für Konto/2FA-Daten)
mkdir -p "$CONFIG_DIR" 2>/dev/null || true
if [ "${AUTH_ENABLED}" = "true" ] && [ ! -f "$CONFIG_DIR/auth.json" ]; then
    log "🆕 Kein Konto gefunden — Ersteinrichtung beim ersten Aufruf im Browser."
    case "$CONFIG_DIR" in
      /config) log "   ⚠️  Tipp: /config als Volume mounten, sonst ist das Konto nach einem Update weg!";;
    esac
fi

export LANGUAGE="${LANGUAGE:-de}"

# ── SERVER_NAME absichern (wird per sed in den Dashboard-Code injiziert) ──
# Nur unkritische Zeichen erlauben, sonst koennte ein Wert wie ';alert(1)//
# in den JS-Code der Seite gelangen.
SAFE_SERVER_NAME=$(printf '%s' "$SERVER_NAME" | tr -cd 'A-Za-z0-9 ._-' | cut -c1-40)
if [ "$SAFE_SERVER_NAME" != "$SERVER_NAME" ]; then
    log "⚠️  SERVER_NAME bereinigt: '${SERVER_NAME}' → '${SAFE_SERVER_NAME}'"
fi
SERVER_NAME="$SAFE_SERVER_NAME"
export SERVER_NAME

# ── Dashboard-Code (assets/js/main.js) mit Exporter-URL/Position patchen ──
# (seit v3.2.1 nicht mehr inline in index.html; nginx gibt main.js nur nach Login heraus)
DASH_JS=/var/www/html/assets/js/main.js
log "🔧 Dashboard konfigurieren..."

# Relative URL /metrics — nginx proxied intern zu Port 9456
METRICS_URL="${EXPORTER_URL:-/metrics}"

sed -i "s|http://EURE-UNRAID-IP:9456/metrics|${METRICS_URL}|g" \
    "$DASH_JS" 2>/dev/null || true
sed -i "s|let SERVER_LAT   = [^;]*;|let SERVER_LAT   = ${SERVER_LAT};|g" \
    "$DASH_JS" 2>/dev/null || true
sed -i "s|let SERVER_LON   = [^;]*;|let SERVER_LON   = ${SERVER_LON};|g" \
    "$DASH_JS" 2>/dev/null || true
sed -i "s|let SERVER_NAME_MAP = '[^']*';|let SERVER_NAME_MAP = '${SERVER_NAME}';|g" \
    "$DASH_JS" 2>/dev/null || true
log "📍 Server-Position: ${SERVER_LAT}, ${SERVER_LON} (${SERVER_NAME})"
if awk -v lat="$SERVER_LAT" 'BEGIN{exit !(lat+0<-90 || lat+0>90)}' 2>/dev/null; then
    log "⚠️  SERVER_LAT=${SERVER_LAT} ungültig (±90) — oft sind Breiten- und Längengrad vertauscht!"
fi
if awk -v lon="$SERVER_LON" 'BEGIN{exit !(lon+0<-180 || lon+0>180)}' 2>/dev/null; then
    log "⚠️  SERVER_LON=${SERVER_LON} ungültig (±180)!"
fi

# Sprache setzen (de oder en)
LANG_VAL="${LANGUAGE:-de}"
if [ "$LANG_VAL" != "de" ] && [ "$LANG_VAL" != "en" ]; then
    log "⚠️  LANGUAGE='${LANG_VAL}' unbekannt — Fallback auf 'de'"
    LANG_VAL="de"
fi
sed -i "s|'LANGUAGE_PLACEHOLDER'|'${LANG_VAL}'|g" \
    "$DASH_JS" 2>/dev/null || true
log "🌐 Sprache: ${LANG_VAL}"

log "✅ Dashboard konfiguriert (Exporter-URL: ${METRICS_URL})"

# ── Echte Besucher-IP hinter Reverse-Proxy (optional) ──
# TRUSTED_PROXIES = IPs/Netze eurer Reverse-Proxys (Komma/Leerzeichen getrennt).
# Nur von diesen Adressen wird X-Forwarded-For geglaubt — sonst zählt immer die
# direkte Gegenstelle (nicht fälschbar, wichtig für die Login-Sperre).
REAL_IP_CONF=/etc/nginx/real_ip.conf
: > "$REAL_IP_CONF"
if [ -n "${TRUSTED_PROXIES:-}" ]; then
    for p in $(printf '%s' "$TRUSTED_PROXIES" | tr ',' ' '); do
        case "$p" in
          *[!0-9A-Fa-f.:/]*|"") log "⚠️  TRUSTED_PROXIES: ungültiger Eintrag '$p' ignoriert";;
          *) echo "set_real_ip_from $p;" >> "$REAL_IP_CONF";;
        esac
    done
    if [ -s "$REAL_IP_CONF" ]; then
        echo "real_ip_header X-Forwarded-For;" >> "$REAL_IP_CONF"
        echo "real_ip_recursive on;" >> "$REAL_IP_CONF"
        log "🔁 Reverse-Proxy vertraut: $(grep -c set_real_ip_from "$REAL_IP_CONF") Eintrag/Einträge (TRUSTED_PROXIES)"
    fi
fi

# ── Exporter ohne root-Rechte vorbereiten ──
# Der Exporter läuft als Benutzer 'stm'. Er braucht nur: Lesen der CrowdSec-DB,
# Schreiben in CONFIG_DIR und (nur bei aktiver Whitelist) die eine Whitelist-Datei.
RUN_USER=stm
# Lesezugriff auf die DB über deren Gruppe (CrowdSec legt sie oft mit 0640 an)
DB_GID=$(stat -c %g "$DB_FILE" 2>/dev/null || echo "")
if [ -n "$DB_GID" ] && [ "$DB_GID" != "0" ]; then
    DB_GRP=$(getent group "$DB_GID" | cut -d: -f1)
    if [ -z "$DB_GRP" ]; then DB_GRP=csdata; addgroup -g "$DB_GID" "$DB_GRP" 2>/dev/null || true; fi
    addgroup "$RUN_USER" "$DB_GRP" 2>/dev/null || true
elif [ "$DB_GID" = "0" ]; then
    addgroup "$RUN_USER" root 2>/dev/null || true
fi
chown -R "$RUN_USER" "$CONFIG_DIR" 2>/dev/null || log "⚠️  Konnte Besitzer von $CONFIG_DIR nicht setzen"
if [ "$WHITELIST_ENABLED" = "true" ]; then
    # Nur genau diese eine Datei beschreibbar machen, nicht den ganzen Ordner
    mkdir -p "$(dirname "$WHITELIST_FILE")" 2>/dev/null || true
    [ -f "$WHITELIST_FILE" ] || : > "$WHITELIST_FILE" 2>/dev/null || true
    chown "$RUN_USER" "$WHITELIST_FILE" 2>/dev/null       || log "⚠️  Whitelist-Datei nicht beschreibbar für $RUN_USER: $WHITELIST_FILE"
fi
# Probe: kann 'stm' die Datenbank wirklich lesen? Sonst Notlösung als root.
if su-exec "$RUN_USER" python3 -c "import sqlite3,sys; sqlite3.connect('file:'+sys.argv[1]+'?mode=ro', uri=True).execute('SELECT 1 FROM alerts LIMIT 1')" "$DB_FILE" 2>/dev/null; then
    EXPORTER_CMD="su-exec $RUN_USER python3 /app/crowdsec_exporter.py"
    log "👤 Exporter läuft ohne root (Benutzer: $RUN_USER)"
else
    EXPORTER_CMD="python3 /app/crowdsec_exporter.py"
    log "⚠️  Benutzer $RUN_USER kann $DB_FILE nicht lesen — Exporter läuft NOTGEDRUNGEN als root."
    log "   Abhilfe: Leserechte der CrowdSec-Datenbank für Gruppe/Andere freigeben (z. B. chmod 640 + passende Gruppe)."
fi

# ── Nginx starten ──
log "🌐 Nginx starten (Dashboard auf Port 8080)..."
nginx -g "daemon off;" &
NGINX_PID=$!

# ── Exporter starten ──
log "📡 Exporter starten (API auf Port 9456)..."
$EXPORTER_CMD &
EXPORTER_PID=$!

log "✅ Alles läuft!"
log "   Dashboard: http://<EURE-IP>:8080  (Login erforderlich)"
if [ "${AUTH_ENABLED:-true}" = "true" ]; then
    log "   🔐 Login aktiv — beim ersten Aufruf Konto anlegen (2FA in den Einstellungen)"
else
    log "   ⚠️  AUTH_ENABLED=false — Dashboard ist OHNE Login erreichbar!"
fi

# ── Warten und bei Absturz neu starten ──
while true; do
    # /proc statt kill -0: ohne CAP_KILL darf root dem Benutzer stm kein Signal schicken
    if [ ! -d "/proc/$EXPORTER_PID" ]; then
        log "⚠️  Exporter abgestürzt — Neustart..."
        $EXPORTER_CMD &
        EXPORTER_PID=$!
    fi
    if [ ! -d "/proc/$NGINX_PID" ]; then
        log "⚠️  Nginx abgestürzt — Neustart..."
        nginx -g "daemon off;" &
        NGINX_PID=$!
    fi
    sleep 10
done
