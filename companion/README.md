# Heatline für Discord

Postet jede beendete Heatline-Aktivität mit Routenbild in einen Discord-Kanal deiner Wahl.

```
WoW (Heatline)  ──Datei──▶  Uploader (Spiele-PC)  ──HTTP──▶  Bot (Docker auf Unraid)  ──▶  Discord
```

- **Warum zwei Teile?** WoW-Addons können nichts ins Internet schicken. Heatline speichert seine Daten in `WTF\…\SavedVariables\Heatline.lua`. Der **Uploader** auf dem Spiele-PC liest diese Datei und schickt neue Aktivitäten an den **Bot**. Der Bot zeichnet das Routenbild und postet.
- **Wann wird gepostet?** WoW schreibt die Datei nur beim **Ausloggen** oder bei **`/reload`**. In Heatline gibt es dafür den Knopf **„Jetzt hochladen“** (Aktivitäten-Seite) bzw. `/heat upload`.
- Es werden **alle beendeten Aktivitäten** gepostet: automatisch beendete (nach der Pause) und von Hand gestoppte. Die laufende Aktivität erst, wenn sie beendet ist.

## 1. Discord-Bot anlegen (einmal)

1. <https://discord.com/developers/applications> → **New Application**, Name z. B. *Heatline*. Als App-Icon passt `assets/logo.png`.
2. Links **Bot** → **Reset Token** → Token kopieren (das ist `DISCORD_TOKEN`, gut aufheben, nicht teilen). Privileged Intents braucht der Bot **keine**.
3. Links **Installation** → *Guild Install*, Scopes `bot` und `applications.commands`, Berechtigungen **View Channels**, **Send Messages**, **Embed Links**, **Attach Files**. Den Install-Link öffnen und den Bot auf euren Server holen.

## 2. Bot auf Unraid starten

Einen **Upload-Token** ausdenken: ein langer Zufallstext, den Uploader und Bot teilen. Im Unraid-Terminal:

```bash
openssl rand -hex 24
```

Dann (Unraid-Terminal):

```bash
mkdir -p /mnt/user/appdata/heatline-bot
cd /mnt/user/appdata/heatline-bot
curl -fsSLO https://raw.githubusercontent.com/Drakner-chio/Heatline/main/companion/docker-compose.yml
nano docker-compose.yml        # DISCORD_TOKEN und UPLOAD_TOKEN eintragen
docker compose up -d
docker logs -f heatline-bot     # "logged in as …" und "waiting for the uploader on port 8787"
```

Das Image `ghcr.io/drakner-chio/heatline-bot:latest` baut GitHub bei jeder Änderung neu. Update: `docker compose pull && docker compose up -d`.

## 3. Kanal festlegen

In Discord (braucht das Recht *Server verwalten*):

- `/heatline kanal #dein-kanal` – hierhin wird gepostet
- `/heatline test` – postet eine Beispiel-Aktivität
- `/heatline status` – zeigt Kanal und Anzahl der Posts

## 4. Uploader auf dem Spiele-PC

1. Unter [Releases → *Heatline Uploader (Discord)*](https://github.com/Drakner-chio/Heatline/releases/tag/uploader-latest) `HeatlineUploader.exe` herunterladen und in einen eigenen Ordner legen, z. B. `C:\Heatline Uploader\`. (Windows SmartScreen kennt die Datei nicht: *Weitere Informationen → Trotzdem ausführen*.)
2. Einmal starten: es entsteht `heatline_uploader.json`. Darin eintragen:
   ```json
   {
     "bot_url": "http://192.168.178.XX:8787",
     "token": "DER-UPLOAD-TOKEN",
     "wow_folder": "C:\\Program Files (x86)\\World of Warcraft",
     "backfill": 0,
     "interval_seconds": 5
   }
   ```
   - `bot_url`: IP deines Unraid-Servers mit Port 8787
   - `wow_folder`: dein WoW-Ordner (der Ordner mit `_retail_`, `_classic_` usw. oder direkt der Versionsordner mit `WTF` darin). Leer lassen = Standardorte durchsuchen. Doppelte Backslashes `\\` in JSON!
   - `backfill`: wie viele **frühere** Aktivitäten beim ersten Start noch gepostet werden sollen (0 = nur neue)
3. Wieder starten. Im Fenster steht, welche Heatline-Dateien beobachtet werden. Offen lassen, solange du spielst.
4. **Automatisch mit Windows starten:** `Win+R` → `shell:startup` → dort eine Verknüpfung zu `HeatlineUploader.exe` ablegen.

Ohne .exe geht es auch mit Python 3.10+: `python companion/uploader/heatline_uploader.py`.

## 5. Im Spiel

Heatline → **Einstellungen → Weiteres → „Ich nutze den Discord-Uploader“** einschalten. Dann gibt es auf der Aktivitäten-Seite den Knopf **„Jetzt hochladen“** (leuchtet, sobald es neue beendete Aktivitäten gibt). Er macht einen `/reload`, der Uploader merkt die neue Datei und der Post kommt ein paar Sekunden später.

## Was gepostet wird

- Titel: Name der Aktivität, darüber Charakter – Realm in Klassenfarbe
- Strecke, Zeit in Bewegung, Ø Tempo, Fortbewegung (zu Fuß, Reittier, …), Zonen
- 🏆 bei neuem Rekord (längste Aktivität, längste Dauer)
- Routenbild der Hauptzone: Spur im Heatline-Look, Start grün, Ziel rot, Maßstab

## Fehlersuche

| Uploader sagt | Lösung |
| --- | --- |
| `Bot nicht erreichbar` | Läuft der Container? Stimmt `bot_url` (IP, Port 8787)? Firewall? |
| `der Bot lehnt den Token ab` | `token` im Uploader ≠ `UPLOAD_TOKEN` im Container |
| `der Bot hat noch keinen Kanal` | In Discord `/heatline kanal` |
| `keine Heatline-Dateien gefunden` | `wow_folder` setzen; einmal mit Heatline eingeloggt gewesen? |

Bereits gepostete Aktivitäten merken sich Uploader (`heatline_uploader_state.json`) und Bot (`/data/heatline-bot.json`), nichts wird doppelt gepostet.

## Entwicklung

```bash
cd companion
pip install -r requirements-dev.txt
python -m pytest -q        # mit lua5.1 im PATH: auch echte Addon-Daten
```

- `heatline_companion/luaparse.py` – liest SavedVariables (nur Daten, es läuft kein Lua)
- `heatline_companion/activities.py` – Aktivitäten aus `HeatlineCharDB`, Texte (de/en)
- `heatline_companion/render.py` – Routenbild (Pillow, Schriften Inter und Space Grotesk, OFL)
- `bot/main.py` – Discord-Bot + HTTP `POST /api/activity` (Bearer-Token), `GET /health`
- `uploader/heatline_uploader.py` – nur Standardbibliothek; GitHub baut daraus `HeatlineUploader.exe`
- Workflow `companion.yml`: Tests → Docker-Image nach ghcr.io → Uploader-Exe als Release `uploader-latest`
