# Debuggen aus dem Editor (VS Code und Zed)

> Die Firmware läuft in Renode, der Editor verbindet sich per GDB. Mit einem Tastendruck (F5) wird gebaut, Renode gestartet, am Breakpoint angehalten und beim Beenden wieder aufgeräumt.

Beteiligt: `scripts/xmc4500/debug-server.sh` (Renode im Hintergrund), `scripts/xmc4500/setup-ide.sh` (erzeugt die Editor-Konfiguration), `scripts/xmc4500/test-debug.sh` (Test).

## 1. Use Cases

```mermaid
flowchart LR
    E([Entwickler])
    subgraph Debuggen
        U1(Beispiel bauen)
        U2(Renode mit GDB-Server starten)
        U3(Breakpoints setzen, Schritt für Schritt ausführen)
        U4(Variablen, Register, Call-Stack ansehen)
        U5(Debug-Sitzung beenden und Renode stoppen)
        U6(Ohne Debugger laufen lassen, Pins ansehen)
    end
    E --> U1
    E --> U2
    E --> U3
    E --> U4
    E --> U5
    E --> U6
```

## 2. Aufbau

```mermaid
flowchart LR
    subgraph Editor
        ED[VS Code / Zed]
        T[Tasks: build, start, stop]
    end
    GDB[arm-none-eabi-gdb<br/>bzw. gdb-multiarch]
    subgraph Renode[Renode, headless]
        GS[GDB-Server :3333]
        RS[Robot Remote Server :1234]
        M[XMC4500 Relax Lite Kit]
    end
    PV[pinview.py :8080]
    ED -->|Debug Adapter / MI| GDB
    GDB -->|remote protocol| GS
    GS --> M
    T -->|debug-server.sh| Renode
    PV -->|XML-RPC| RS
    RS --> M
```

`debug-server.sh start` schreibt `output/xmc4500-debug/session.resc` (ELF laden, Plattform laden, `machine StartGdbServer 3333 true`), startet Renode abgetrennt (`setsid`, Log in `output/xmc4500-debug/renode.log`, PID in `renode.pid`) und kehrt zurück, sobald GDB- und Robot-Port offen sind. Dadurch taugt es als Pre-Launch-Task beider Editoren. Die Emulation startet erst, wenn GDB sich verbindet (`StartGdbServer … true`; jede TCP-Verbindung zum GDB-Port zählt, deshalb prüft das Skript die Ports nur passiv mit `ss`) (oder sofort mit `--run`); bis dahin steht die CPU am Reset-Vektor.

## 3. Ablauf einer Debug-Sitzung

```mermaid
sequenceDiagram
    actor Dev as Entwickler
    participant Ed as Editor
    participant Task as Task (debug-server.sh)
    participant R as Renode
    participant G as arm-none-eabi-gdb
    Dev->>Ed: F5 (Debug starten)
    Ed->>Task: renode: build (./build.sh GPIO_Toggle)
    Ed->>Task: renode: start <ELF>
    Task->>R: Renode starten, ELF laden, GDB-Server :3333
    R-->>Task: Port offen
    Task-->>Ed: Task beendet (Renode läuft im Hintergrund)
    Ed->>G: gdb starten
    G->>R: target remote :3333
    R-->>G: angehalten am Reset-Handler
    G->>R: tbreak main, continue
    R-->>G: Stop in main() (main.c:Zeile)
    Ed-->>Dev: Quelltext, Variablen, Call-Stack
    Dev->>Ed: Schritt / Weiter / Breakpoint
    Ed->>G: step, next, continue
    G->>R: Schritt über das GDB-Protokoll
    Dev->>Ed: Debug beenden
    Ed->>Task: renode: stop
    Task->>R: SIGTERM an die Prozessgruppe
```

## 4. Schritt für Schritt: manuell (ohne Editor)

```bash
# 1. Projekt bauen und Renode starten (CPU wartet auf den Debugger)
scripts/xmc4500/debug-server.sh start GPIO_Toggle     # Target (wird mit ./build.sh gebaut) oder ein ELF-Pfad

# 2. Debugger verbinden (ELF: $XMC_BUILD_DIR/firmware/GPIO_Toggle.elf)
/opt/Tools/mtb-gcc-arm-eabi/14.2.1/gcc/bin/arm-none-eabi-gdb \
    $XMC_EXAMPLES_DIR/build/firmware/GPIO_Toggle.elf
(gdb) target remote :3333
(gdb) tbreak main
(gdb) continue
(gdb) next
(gdb) print result
(gdb) monitor machine Reset      # Renode-Monitor-Kommandos per "monitor"
(gdb) quit

# 3. Aufräumen
scripts/xmc4500/debug-server.sh stop
```

Weitere Aufrufe: `debug-server.sh status`, `debug-server.sh start <Target|ELF> --run` (sofort laufen lassen, z. B. für den [Pin-Viewer](pinview.md)). Ports: `XMC_GDB_PORT` (3333) und `XMC_MONITOR_PORT` (1234). Ein laufender Server wird beim erneuten `start` ersetzt.

Hinweise:

- Der ELF wird aus `$XMC_BUILD_DIR/firmware/<Target>.elf` genommen (Standard-Build-Verzeichnis `$XMC_EXAMPLES_DIR/build`) und mit Debug-Informationen (`-g`) gebaut; die Quelltextzeilen stimmen mit dem Firmware-Projekt in `$XMC_EXAMPLES_DIR` überein.
- Breakpoints im Flash sind Software-Breakpoints (Renode setzt sie im Übersetzer). Die Anzahl ist nicht auf 6 Hardware-Comparatoren begrenzt.
- Wird der Debugger getrennt, läuft die Emulation weiter. Zum Anhalten im Pin-Viewer „Pause“ drücken oder `debug-server.sh stop`.

## 5. VS Code einrichten

Voraussetzung: Erweiterung **C/C++** (`ms-vscode.cpptools`).

```bash
scripts/xmc4500/setup-ide.sh GPIO_Toggle   # ein Target; wird in XMC_EXAMPLES_DIR geschrieben
code $XMC_EXAMPLES_DIR
```

Das Skript schreibt in das Firmware-Projekt `XMC_EXAMPLES_DIR` (ein Target je Aufruf; ein neuer Aufruf ersetzt die vorige Konfiguration):

| Datei | Inhalt |
|---|---|
| `.vscode/tasks.json` | `renode: build` (`./build.sh GPIO_Toggle`), `renode: start` (baut, startet Renode), `renode: stop`, `renode: run with pin view` |
| `.vscode/launch.json` | Konfiguration „Renode: debug GPIO_Toggle“ (`cppdbg`, `miDebuggerPath` = ARM-GDB, `miDebuggerServerAddress` = `localhost:3333`, `stopAtEntry` = Halt in `main`, `preLaunchTask` = `renode: start`, `postDebugTask` = `renode: stop`) |

Danach **F5** drücken (Run and Debug → „Renode: debug …“). Die Pfade im Skript sind absolut; wurde die ARM-GDB an anderer Stelle installiert, vorher `XMC_GDB=/pfad/arm-none-eabi-gdb` setzen.

```mermaid
flowchart TD
    A([F5]) --> B[preLaunchTask: renode: start]
    B --> C[dependsOn: renode: build, ./build.sh GPIO_Toggle]
    C --> D{Build ok?}
    D -- nein --> X([Abbruch, Fehler im Problems-Panel])
    D -- ja --> E[debug-server.sh start ELF]
    E --> F[cppdbg startet arm-none-eabi-gdb]
    F --> G[target remote localhost:3333]
    G --> H[tbreak main, continue]
    H --> I([Stop in main])
    I --> J{Debug beenden?}
    J -- ja --> K[postDebugTask: renode: stop]
```

## 5a. Start-up-Code vor `main()` debuggen

Nach dem Verbinden steht die CPU **am Reset-Vektor** (`Reset_Handler`, 0x08000200), noch bevor eine Instruktion ausgeführt wurde. Der Weg bis `main()` (Start-up-Code in Assembler, `SystemInit`, `SystemCoreClockSetup`, `__libc_init_array`, …) lässt sich also von Anfang an durchsteppen. Nicht `continue` geben, und nicht `tbreak main` setzen.

- **VS Code:** Konfiguration **„Renode: debug <Projekt> (start-up code)“** (von `setup-ide.sh` mitgeneriert). Sie hält am Reset-Handler an (`stopAtEntry: false`, `launchCompleteCommand: None`). Das Disassembly öffnet man mit „Open Disassembly View“ (Befehlspalette) oder dem Kontextmenü im Call-Stack; Einzelschritte auf Instruktionsebene gehen dort mit dem Schaltknopf „Step Instruction“ (Befehlspalette: „Debug: Step Into Instruction“ im Disassembly-Fenster). In der Debug-Konsole funktionieren GDB-Befehle mit dem Präfix `-exec`, z. B. `-exec stepi`, `-exec x/8i $pc`, `-exec info registers`.
- **Zed:** Szenario **„Renode: debug <Projekt> (start-up code)“** (`stopOnEntry: true`).
- **GDB direkt:**

```bash
scripts/xmc4500/debug-server.sh start <Projekt>
arm-none-eabi-gdb <ELF>
(gdb) target remote :3333
(gdb) x/8i $pc                  # Disassembly ab dem Reset-Handler
(gdb) stepi                     # eine Instruktion (nexti: ohne in Aufrufe hinein)
(gdb) info registers pc sp lr
(gdb) set disassemble-next-line on       # zeigt nach jedem Schritt die nächste Instruktion
(gdb) layout asm                         # Textoberfläche mit Disassembly (TUI)
(gdb) break SystemInit                   # Funktion des Start-up-Codes ansteuern
(gdb) continue
(gdb) tbreak main
(gdb) continue                           # weiter bis main()
```

Hilfreiche Haltepunkte im Start-up-Code (Namen aus `arm-none-eabi-nm -n <ELF>`): `Reset_Handler` (0x08000200, springt zu seiner Initialisierung), `SystemInit`, `SystemCoreClockSetup`, `__libc_init_array`, `main`.

Hinweise:

- Die XMC-Lib-Dateien (`system_XMC4500.c`) liegen im Projekt unter `mtb_shared/.../Source/`; GDB zeigt dort Quelltext an. Das Start-up-Assembler (`Reset_Handler`) hat keine Debug-Zeilen, deshalb erscheint er nur als Disassembly.
- Zugriffe auf noch nicht modellierte Peripherie in der Start-up-Phase stehen im Renode-Log (`output/xmc4500-debug/renode.log`) als `non existing peripheral` oder `Unhandled`.
- Beim Schritt über Instruktionen läuft die Emulationszeit nur beim Fortsetzen; Timer und Takt (SCU) verhalten sich also wie auf dem Chip nur während `continue`/Schritten.

## 6. Zed einrichten

Zed hat einen eingebauten Debugger. Für ARM-Ziele braucht der **GDB-Adapter** ein GDB ab Version 14 mit DAP-Unterstützung (`gdb -i dap`) **und** ARM-Support. Die in `/opt/Tools/mtb-gcc-arm-eabi` mitgelieferte `arm-none-eabi-gdb` ist dafür **nicht** geeignet (ohne Python/DAP gebaut). Installieren:

```bash
sudo apt install gdb-multiarch        # Ubuntu >= 24.04 liefert GDB 15/16 mit DAP
scripts/xmc4500/setup-ide.sh ~/pfad/zu/GPIO_Toggle
zed ~/pfad/zu/GPIO_Toggle
```

| Datei | Inhalt |
|---|---|
| `.zed/tasks.json` | dieselben Tasks wie bei VS Code (`task: spawn`) |
| `.zed/debug.json` | Szenario „Renode: debug GPIO_Toggle“ (Adapter `GDB`, `request: attach`, `target: localhost:3333`, `build: renode: start`) |
| `.zed/settings.json` | `dap.GDB.binary` = `gdb-multiarch` (mit `XMC_GDB_DAP` änderbar) |

Start: Debug-Panel (`debugger: start`, Strg+Shift+D bzw. F4) → „Renode: debug GPIO_Toggle“. Zed führt zuerst den Build-Task `renode: start` aus. Zum Beenden den Task `renode: stop` ausführen (Zed kennt kein Post-Debug-Task; ein neuer Start ersetzt den alten Renode-Prozess ohnehin).

> **Stand der Prüfung:** Der GDB-Teil (Verbinden, Breakpoint in `main`, Schritte, Backtrace) ist mit `arm-none-eabi-gdb` automatisch getestet. Die Konfigurationsdateien für VS Code und Zed sind syntaktisch geprüft, aber in dieser Umgebung **nicht in den Editoren selbst ausgeführt** worden (kein VS Code installiert; für Zed fehlt `gdb-multiarch`). Falls Zed einen anderen Feldnamen für das Remote-Ziel erwartet (`target` ist die Bezeichnung der GDB-DAP-Spezifikation), bitte in `.zed/debug.json` anpassen.

## 7. Was der Test prüft

`scripts/xmc4500/test.sh debug` (= `scripts/xmc4500/test-debug.sh`):

| Prüfung | Inhalt |
|---|---|
| debug server starts | `debug-server.sh start GPIO_Toggle` meldet „Renode ready“ |
| firmware does not run before a debugger connects | nach dem Start ohne Debugger bleibt der Zähler `ExecutedInstructions` bei 0 |
| gdb stops at main() with source line | `target remote :3333`, `tbreak main`, `continue`: Stopp in `main () at …/main.c` |
| gdb can step | `next` liefert die nächste Quelltextzeile |
| (Pin-Viewer) | siehe [pinview.md](pinview.md) |

Läuft nur, wenn `arm-none-eabi-gdb` gefunden wird (sonst „SKIP“); `XMC_GDB` setzt den Pfad.

## 8. Fehlersuche

| Symptom | Ursache / Abhilfe |
|---|---|
| `port 3333 is already in use` | alter Renode oder anderer GDB-Server: `debug-server.sh stop`, `ss -ltnp \| grep 3333` |
| GDB: `Connection timed out` | Renode ist beendet: `output/xmc4500-debug/renode.log` ansehen |
| Breakpoint wird nie erreicht | Firmware läuft nicht bis dorthin (Fehler im Modell?) – im Renode-Log nach `Unhandled`/`non existing peripheral` suchen |
| Editor zeigt keinen Quelltext | ELF und Quellen passen nicht zusammen: Beispiel neu bauen (`./build.sh <Target>`) |
| nach `continue` bleibt GDB hängen | Emulation nicht gestartet – `--run` beim Start oder im Pin-Viewer „Start“ |
