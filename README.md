# Gambit Online

Ein Schachtrainer zum Eröffnungen lernen und gegen Stockfish spielen.

## Veröffentlichen mit GitHub Pages

1. Lade `index.html` in das Stammverzeichnis deines GitHub-Repositorys.
2. Öffne im Repository **Settings → Pages**.
3. Wähle **Deploy from a branch**, dann den Branch `main` und den Ordner `/ (root)`, und speichere.
4. Warte, bis GitHub Pages die Website veröffentlicht hat. Die öffentliche Adresse wird dort angezeigt.

## Supabase-Anmeldung und Freunde

Die Website ist bereits mit dem Gambit-Supabase-Projekt und dessen öffentlichen Publishable Key verbunden. Der Schlüssel ist für die Verwendung im Browser gedacht; private Secret Keys gehören niemals in diese HTML-Datei.

Die Tabellen und Zugriffsschutzregeln liegen in `supabase.sql` und wurden im Projekt eingerichtet. Nach dem Veröffentlichen muss in Supabase unter **Authentication → URL Configuration** die GitHub-Pages-Adresse als **Site URL** und als erlaubte Redirect URL eingetragen werden. Die Anmeldung verwendet E-Mail und Passwort; Freundesanfragen und Herausforderungen werden in Supabase gespeichert.

## Funktionen und Grenzen

- Schachbrett mit Ziehen oder Auswahl von Figur und Zielfeld
- Eröffnungslektionen mit Zugpfeilen und automatischer Antwort für Schwarz
- Stockfish im Browser mit einstellbarer ungefährer Spielstärke von 400 bis 2400 Elo
- Partieanalyse mit Zugbewertungen und Hinweisen
- Registrierung und Anmeldung, Freunde, Anfragen und Herausforderungen
- QR-Code für einen eingegebenen öffentlichen HTTPS-Link

Stockfish, die Schachregeln, Supabase und der QR-Code-Dienst benötigen eine Internetverbindung. Stockfish wird beim Spielen aus einem CDN geladen; die Ladezeit hängt von Verbindung und Gerät ab. QR-Codes werden durch einen externen QR-Dienst erstellt.

Herausforderungen verwalten Einladungen, bieten aber noch keinen synchronisierten Online-Schachraum für zwei Spieler.
