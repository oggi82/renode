# Pin-Viewer (Python)

> Eine kleine Weboberfläche, die die Zustände aller Port-Pins des XMC4500 live zeigt und es erlaubt, Eingänge (Taster) von außen zu schalten. Nur Python-Standardbibliothek, kein Zusatzpaket, kein Tk.

Datei: `scripts/xmc4500/pinview.py` (Test: `scripts/xmc4500/test-debug.sh`).

## 1. Use Cases

```mermaid
flowchart LR
    E([Entwickler])
    subgraph Pin-Viewer
        U1(Pegel aller Pins sehen)
        U2(Ausgang / Eingang / Alternativfunktion erkennen)
        U3(Eingang anklicken: Taster simulieren)
        U4(Emulation starten, anhalten, zurücksetzen)
        U5(Beschriftung der Kit-Pins: LED1, BUTTON1, …)
    end
    E --> U1
    E --> U2
    E --> U3
    E --> U4
    U1 --> U5
```

## 2. Schnellstart

```bash
scripts/xmc4500/debug-server.sh start GPIO_Toggle --run     # Renode im Hintergrund, Firmware läuft
scripts/xmc4500/pinview.py                                  # dann im Browser: http://localhost:8080
scripts/xmc4500/debug-server.sh stop                        # am Ende
```

Optionen: `--monitor host:port` (Standard `localhost:1234`), `--http 8080`, `--interval 0.25` (Abfragezeit in Sekunden). Im Editor: Task **„renode: run with pin view“** (siehe [debugging.md](debugging.md)).

Der Viewer kann gleichzeitig zum Debugger laufen: GDB nutzt Port 3333, der Viewer den Robot-Remote-Port 1234.

## 3. Bedienung

| Darstellung | Bedeutung |
|---|---|
| grüner Kreis | Eingang, Pad high |
| grauer Kreis | Eingang, Pad low |
| Quadrat | Ausgang (Push-Pull oder Open-Drain, `IOCR.PC` hat Bit 4) |
| schraffiert | Ausgang einer Alternativfunktion (peripheriegesteuert, `PC & 7 != 0`) |
| ausgeblendet | Pin ist im Gehäuse nicht herausgeführt (`Pn_PDISC` bei den digitalen Ports) |
| Beschriftung | Kit-Belegung: P1.0 LED2, P1.1 LED1, P1.14 BUTTON1, P1.15 BUTTON2 |

- **Klick auf einen Eingang** schaltet den von außen angelegten Pegel (`sysbus.portN OnGPIO <pin> true/false`), wie ein Taster oder ein externes Gerät. Beim ersten Klick wird high angelegt, beim nächsten low.
- **Start / Pause / Reset** senden `start`, `pause`, `machine Reset` an Renode.
- Ein Hover über einen Pin zeigt Name (`P1.14`), Label und den Rohwert von `PC`.

## 4. Architektur

```mermaid
flowchart LR
    B[Browser<br/>HTML + JavaScript]
    subgraph pinview.py
        H[HTTP-Server<br/>/ /state /drive /cmd]
        S[State<br/>letzter Schnappschuss]
        P[Poll-Thread<br/>alle 250 ms]
        M[Monitor<br/>XML-RPC-Client]
    end
    R[Renode<br/>Robot Remote Server :1234]
    B -->|GET /state alle 250 ms| H
    B -->|POST /drive, /cmd| H
    H --> S
    H --> M
    P --> S
    P --> M
    M -->|run_keyword ExecuteCommand| R
```

Gesprochen wird der **Robot-Remote-Server** von Renode (derselbe Weg wie bei `renode-test`), nicht der Telnet-Monitor: Der Telnet-Monitor akzeptiert nur eine Sitzung und nimmt nach dem Trennen keine neue mehr an. Jeder Befehl ist ein XML-RPC-Aufruf `run_keyword("ExecuteCommand", ["<Monitor-Befehl>"])`.

Pro Port werden sechs Register gelesen: `Pn_IN` (0x24), `Pn_IOCR0…12` (0x10…0x1C) und `Pn_PDISC` (0x60) über `sysbus.portN ReadDoubleWord <offset>`. Das sind bei neun Ports (P0–P6, P14, P15) etwa 54 Aufrufe pro Abfrage. `Pn_IN` liefert den Pegel am Pad, also bei Ausgängen den Ausgangspegel und bei Eingängen den von außen angelegten Pegel (siehe [gpio-eru.md](gpio-eru.md)).

## 5. Ablauf

```mermaid
sequenceDiagram
    participant Br as Browser
    participant V as pinview.py
    participant R as Renode
    loop alle 250 ms (Poll-Thread)
        V->>R: ReadDoubleWord port0..15 (IN, IOCR, PDISC)
        R-->>V: Registerwerte
        V->>V: Schnappschuss ersetzen
    end
    loop alle 250 ms (Browser)
        Br->>V: GET /state
        V-->>Br: JSON {ports, labels, error}
        Br->>Br: LEDs neu zeichnen
    end
    Br->>V: POST /drive?port=1&pin=14&level=1 (Klick auf BUTTON1)
    V->>R: sysbus.port1 OnGPIO 14 true
    R-->>V: ok
    V-->>Br: {"ok": true}
    Note over R: GPIO-Port setzt den Pegel,<br/>Firmware sieht den Taster
```

```mermaid
flowchart TD
    A([pinview.py starten]) --> B[Verbindung zum Robot-Server, Befehl version]
    B --> C{erreichbar?}
    C -- nein --> X([Fehlermeldung, Ende])
    C -- ja --> D[Poll-Thread und HTTP-Server starten]
    D --> E[Browser öffnet die Seite]
    E --> F{Renode noch erreichbar?}
    F -- ja --> G[Pins zeichnen]
    F -- nein --> H[Fehlerzeile 'Renode: …', letzter Stand verschwindet]
    G --> F
    H --> F
```

## 6. HTTP-Schnittstelle

| Anfrage | Antwort |
|---|---|
| `GET /` | die Seite |
| `GET /state` | `{"ports": [{"port": 1, "in": 16386, "pc": [16, 16, 0, …], "pdisc": 0}, …], "labels": {"1.1": "LED1", …}, "error": null}` |
| `POST /drive?port=1&pin=14&level=1` | `{"ok": true}`; `400` bei ungültigem Port/Pin |
| `POST /cmd?name=start|pause|reset` | `{"ok": true}`; `404` bei unbekanntem Namen |

Die Schnittstelle ist so gehalten, dass sie auch aus Skripten oder anderen Werkzeugen nutzbar ist (`curl localhost:8080/state`). Der Server bindet nur an `127.0.0.1`.

## 7. Erweitern

- **Weitere Beschriftungen:** Tabelle `LABELS` oben in `pinview.py` (Schlüssel `"<Port>.<Pin>"`).
- **Weitere Ports:** Liste `PORTS` (auch in der Plattformbeschreibung müssen sie `portN` heißen).
- **Weitere Daten** (z. B. Zähler, Register anderer Peripherie): in `read_port` bzw. einer neuen Funktion über `Monitor.read(<peripheral>, <offset>)` oder `Monitor.command("<Monitor-Befehl>")` holen und im JSON ausgeben; die Seite rendert alles in `render(s)`.
- **Mit Renode-Ereignissen statt Abfrage:** Aktuell wird abgefragt (einfach, robust). Für sehr schnelle Signale (PWM, > 100 Hz) eignet sich das nicht; dort sind `LED Tester`/Logik-Analysator-Funktionen von Renode (`logLevel`, `Analyzer`) die bessere Wahl.

## 8. Tests

`scripts/xmc4500/test.sh debug` startet `GPIO_Toggle`, den Viewer auf Port 18080 und prüft:

| Prüfung | Inhalt |
|---|---|
| page is served | `GET /` liefert die Seite |
| P1.0 and P1.1 are outputs | `PC` von P1.0 und P1.1 hat Bit 4 (Push-Pull-Ausgang) |
| LED1 (P1.1) toggles | `Pn_IN` Bit 1 ist innerhalb von 5 s sowohl 0 als auch 1 |
| driving P1.14 is visible | nach `POST /drive` zeigt P1.14 high |
| invalid pin is rejected | ungültiger Port liefert `400` |
| pause/start/reset accepted | die drei Befehle liefern `ok` |

Die grafische Darstellung (JavaScript im Browser) wird nicht automatisch getestet; der Test deckt Server, Renode-Anbindung und Datenformat ab.
