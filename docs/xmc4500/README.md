# Infineon XMC4500 / Relax Lite Kit in Renode

Diese Dokumentation beschreibt die Simulation des **XMC4500-F100x1024** auf dem **XMC4500 Relax Lite Kit** in Renode:
welche Komponenten (Peripherals) es gibt, wie man sie **manuell** entwickelt und prüft, und was die **automatischen Tests** tun.
Jede Komponente hat eine eigene Seite (Liste unten) mit Use-Case-, Klassen-, Sequenz- und Aktivitätsdiagrammen.

Diagramme sind in [Mermaid](https://mermaid.js.org) geschrieben und werden von GitHub direkt gerendert.

## Überblick

```mermaid
flowchart LR
    subgraph Host
        FW["Beispiel-Firmware<br/>$XMC_EXAMPLES_DIR (./build.sh &lt;target&gt; → ELF)"]
        RT["Robot-Test<br/>tests/platforms/xmc4500/*.robot"]
    end
    subgraph Renode
        CPU["CortexM (M4F) + NVIC"]
        MEM["Flash / PSRAM / DSRAM1 / DSRAM2"]
        PER["Peripherals (C#)<br/>SCU, PORT, USIC, CCU4/8, VADC, ..."]
        BRD["Board: LEDs, Buttons"]
    end
    FW -- LoadELF --> MEM
    CPU <--> MEM
    CPU <-- "MMIO / IRQ" --> PER
    PER <--> BRD
    RT -- "Execute Command / Tester" --> Renode
    RT -- "./build.sh &lt;target&gt;" --> FW
```

Dateien:

| Was | Wo |
|---|---|
| CPU/SoC-Beschreibung | `platforms/cpus/xmc4500.repl` |
| Board (LEDs, Buttons) | `platforms/boards/xmc4500_relax_lite_kit.repl` |
| Start-Skript | `scripts/single-node/xmc4500_relax_lite_kit.resc` |
| Peripheral-Modelle (C#) | `src/Infrastructure/src/Emulator/Peripherals/Peripherals/**/XMC4XXX_*.cs` (Submodul) |
| Robot-Tests | `tests/platforms/xmc4500/<komponente>.robot`, Ressource `xmc4500.resource` |
| Hilfsskripte | `scripts/xmc4500/*.sh` |
| Doku | `docs/xmc4500/` |
| Beispiel-Firmware (extern) | Verzeichnis des CMake-Projekts mit `build.sh` (`XMC_EXAMPLES_DIR`, kein Standardwert); Build-Verzeichnis `XMC_BUILD_DIR` (Standard `$XMC_EXAMPLES_DIR/build`) |
| Handbücher (extern) | `~/mtw/docs/` (Reference Manual, Kit-Beschreibung) |

## Komponenten

| Komponente (slug) | Peripherals | Beispiele | Doku |
|---|---|---|---|
| `platform` | CPU, Speicher, SCU-Basis, USIC-UART (Hello World) | `UART_Printf` | [platform.md](platform.md) |
| `gpio-eru` | PORT, ERU (Event Request Unit) | `GPIO_Toggle`, `ERU_EXTINT`, `ERU_HIB_IO` | [gpio-eru.md](gpio-eru.md) |
| `scu-wdt-rtc` | SCU (Interrupts, Trap, Sleep), Brownout, WDT, RTC/Hibernate | `SCU_Sleep`, `Brownout_Detection`, `WDT_FEED`, `WDT_Prewarning`, `RTC_Alarm`, `Empty_XMC_App` | [scu-wdt-rtc.md](scu-wdt-rtc.md) |
| `usic` | USIC-Kanal: UART (+FIFO), SPI, I2C | `UART_Printf`, `UART_Transmit`, `UART_Transmit_Receive_FIFO_Interrupts`, `SPI_Master`, `SPI_EXTTRG_transmit`, `SPI_QSPI_Flash`, `I2C_Master_and_Slave` | [usic.md](usic.md) |
| `ccu4` | CCU4 (4 Slices je Einheit) | `CCU4_PWM`, `CCU4_Timer`, `CCU4_Timer_Concatenation` | [ccu4.md](ccu4.md) |
| `ccu8` | CCU8 | `CCU8_Capture`, `CCU8_PWM`, `CCU8_PWM_Complementary`, `CCU8_Timer`, `CCU8_Timer_Concatenation`, `CCU8_Timer_Synchronous_Start` | [ccu8.md](ccu8.md) |
| `vadc-dac` | VADC, DAC | `VADC_Background`, `VADC_EMUX`, `VADC_Queue`, `VADC_Scan`, `DAC_Sine_Wave`, `CCU8_TRIGGERED_VADC_MEASUREMENT` | [vadc-dac.md](vadc-dac.md) |
| `dma-fce` | GPDMA0/1, FCE (CRC) | `DMA_M2M`, `DMA_Ring_Buffer`, `DMA_GPIO`, `DMA_PWM`, `DMA_FCE`, `FCE_CRC`, `UART_DMA`, `SPI_DMA` | [dma-fce.md](dma-fce.md) |
| `can` | MultiCAN | `CAN_Loopback`, `CAN_Transmitter`, `CAN_Receiver` | [can.md](can.md) |
| `flash` | FLASH0/PMU (Programmieren, Löschen, Status) | `Flash_Program`, `Flash_EEPROM` | [flash.md](flash.md) |
| `posif` | POSIF | `POSIF_Hall`, `POSIF_QD` | [posif.md](posif.md) |
| `rtos-misc` | FreeRTOS-Lauf, sonstige | `FreeRTOS_Blinky`, `emUSB-Device_HID_Generic` (USB nur, wenn sinnvoll) | [rtos-misc.md](rtos-misc.md) |

## Werkzeuge

| Werkzeug | Zweck | Doku |
|---|---|---|
| `scripts/xmc4500/debug-server.sh` | Renode im Hintergrund mit GDB-Server (:3333) und Robot-Server (:1234) | [debugging.md](debugging.md) |
| `scripts/xmc4500/setup-ide.sh` | erzeugt VS-Code- und Zed-Konfiguration (F5 = bauen, starten, debuggen) | [debugging.md](debugging.md) |
| `scripts/xmc4500/pinview.py` | Pins grafisch im Browser, Eingänge klickbar | [pinview.md](pinview.md) |
| `scripts/xmc4500/test.sh debug` | Test für GDB-Anbindung und Pin-Viewer | beide Seiten |

## Stand

Alle Komponenten sind umgesetzt und haben einen Robot-Test; die Übersicht, welches der 48 Beispiele ohne Warnungen läuft und welches nicht, steht in [example-status.md](example-status.md). Bekannte Lücken:

- `emUSB-Device_HID_Generic`: kein USB0-Modell, Begründung in [rtos-misc.md](rtos-misc.md).
- Alternativfunktionen (Peripheral-Ausgang an Port-Pin) sind im Port als Mechanismus vorhanden ([gpio-eru.md](gpio-eru.md)), aber nicht für CCU/USIC/CAN verdrahtet. Die Tests verbinden Signale direkt oder über Test-`.repl`-Dateien.
- `ERU_HIB_IO`: der Pfad HIB_IO → SCU → ERU0 ist nicht durchgängig modelliert (der Test speist den ERU-Eingang direkt ein).
- Die Beispiele `WDT_FEED` und `WDT_Prewarning` konfigurieren ein Watchdog-Fenster (720 bis 840 Mio. Takte) bei 32,768 kHz Standby-Takt. Das Modell folgt dem Reference Manual: die erste Fütterung nach 1 s ist ein Bad Service mit Reset (siehe [scu-wdt-rtc.md](scu-wdt-rtc.md)).

## Manuell zum Ziel: Schritt für Schritt

Das Prinzip: **Die echte Firmware sagt, was modelliert werden muss.** Man lässt sie laufen, sieht, wo sie hängt oder
welche Register ins Leere greifen, modelliert genau das, und wiederholt.

```mermaid
flowchart TD
    A([Start: Beispiel wählen]) --> B["Bauen:<br/>scripts/xmc4500/build-example.sh Target"]
    B --> C["ELF analysieren:<br/>readelf / nm / objdump"]
    C --> D["Headless ausführen:<br/>scripts/xmc4500/run-example.sh Example 1"]
    D --> E{"Warnungen im Log?<br/>non existing peripheral<br/>Unhandled read/write"}
    E -- ja --> F["Register im Reference Manual nachschlagen<br/>(~/mtw/docs, pdftotext)"]
    F --> G["C#-Peripheral erweitern<br/>(Registers.X.Define ...)"]
    G --> H["In .repl einhängen,<br/>IRQ-Leitungen verdrahten"]
    H --> I["Bauen:<br/>./build.sh --skip-fetch"]
    I --> D
    E -- nein --> J{"Firmware tut,<br/>was sie soll?<br/>(UART-Ausgabe, LED, ...)"}
    J -- nein --> C
    J -- ja --> K["Robot-Test schreiben<br/>tests/platforms/xmc4500/&lt;slug&gt;.robot"]
    K --> L["scripts/xmc4500/test.sh &lt;slug&gt;"]
    L --> M([Committen])
```

1. **Beispiel bauen**: `scripts/xmc4500/build-example.sh GPIO_Toggle` (ruft `$XMC_EXAMPLES_DIR/build.sh GPIO_Toggle` auf und gibt den ELF-Pfad aus). Die Targets listet `$XMC_EXAMPLES_DIR/build.sh list`; alle Targets: `build-example.sh all`.
2. **ELF verstehen** (nie den ELF mit einem Texteditor/`Read` öffnen):
   - `arm-none-eabi-readelf -hlS app.elf` zeigt Einstiegspunkt und Segmente (Speicherlayout!).
   - `arm-none-eabi-objdump -d app.elf > dis.txt` und in `dis.txt` die abgefragten Funktionen lesen. Die Literal-Pools (`.word 0x4003xxxx`) verraten alle Peripherie-Basisadressen.
   - Pollschleifen erkennt man an `ldr … ; lsls rX,#n ; bpl/bmi`; `lsls #n` zeigt das gepollte Bit (`#31` → Bit 0, `#29` → Bit 2).
3. **Ausführen**: `scripts/xmc4500/run-example.sh GPIO_Toggle 3` startet Renode headless für 3 virtuelle Sekunden. UART-Ausgabe (`usic0ch0`) erscheint im Log. Zusätzliche Monitor-Befehle als dritter Parameter, z. B. `"logLevel -1 sysbus.nvic"` oder `"sysbus.cpu LogFunctionNames true"`.
4. **Log lesen**: `ReadDoubleWord from non existing peripheral at 0x…` → fehlendes Peripheral/Register. Steht dieselbe Adresse tausendfach im Log, ist das die Pollschleife, an der die Firmware hängt. `Unhandled read/write to offset …` mit `Tags:` → ein bisher nur getaggtes Bit wird wirklich benutzt.
5. **Register nachschlagen**: PDFs liegen in `~/mtw/docs`. Mit `pdftotext -layout infineon-xmc4500-rm-v1.6-2016-um-en.pdf rm.txt` durchsuchbar machen, dann `grep -n "Register Name" rm.txt`.
6. **Peripheral schreiben** (C#, Submodul `src/Infrastructure`): siehe Skill `.claude/skills/renode-add-mcu/SKILL.md`, Abschnitt "Writing peripherals". Neue Datei **in `Infrastructure.csproj` eintragen**.
7. **In die `.repl` einhängen** (`platforms/cpus/xmc4500.repl`), Interrupt-Leitungen mit `-> nvic@<irq>` verdrahten. IRQ-Nummern stehen im Reference Manual (Interrupt Node Assignment).
8. **Bauen**: `./build.sh --skip-fetch` (inkrementell ca. 1 Minute; die Option `--net` gibt es nicht mehr, .NET ist der Standard). Nach einem Sync mit Upstream vorher `git submodule update --init lib/Migrant lib/bc-csharp` ausführen (mit `--skip-fetch` aktualisiert das Build-Skript die Submodule nicht; veraltete Stände führen zu Fehlern in Upstream-Code). Bei Fehlern `grep -E " error |Error\(s\)"`.
9. **Zustand beobachten**: Im Monitor (`./renode --console`) mit `sysbus ReadDoubleWord 0x…`, `sysbus.port1.led1 State`, `sysbus.cpu PC`, jeweils zwischen `emulation RunFor '0.1'`.
10. **Test schreiben und starten**: siehe unten.

## Was die Tests tun

Jede Komponente hat **eine** Robot-Datei `tests/platforms/xmc4500/<slug>.robot`. Ein Test-Case entspricht einem Beispielprogramm
(oder einem Teilverhalten davon). Gemeinsamer Ablauf:

```mermaid
sequenceDiagram
    autonumber
    participant S as scripts/xmc4500/test.sh
    participant RT as renode-test (Robot)
    participant K as xmc4500.resource
    participant M as build.sh (XMC_EXAMPLES_DIR)
    participant R as Renode
    participant F as Firmware (ELF)
    S->>RT: tests/platforms/xmc4500/<slug>.robot
    RT->>K: Create XMC4500 Machine With UART Tester <Target>
    K->>M: build.sh <Target> (BUILD_DIR=XMC_BUILD_DIR)
    M-->>K: build/firmware/<Target>.elf
    K->>R: set bin @elf / include xmc4500_relax_lite_kit.resc
    RT->>R: Start Emulation
    R->>F: führt Firmware aus (Cortex-M4F)
    F-->>R: MMIO auf Peripherals, UART-Ausgabe, GPIO
    R-->>RT: Terminal-/LED-/Registerzustand
    RT->>RT: Assertions (Wait For Line On Uart, Assert LED State, ...)
    RT-->>S: Ergebnis (OK / FAIL), Logs in tests/ und robot_output
```

Typische Assertions:

| Was prüfen | Keyword |
|---|---|
| Text auf der UART | `Create Terminal Tester sysbus.usic0ch0` → `Wait For Line On Uart  text  timeout=5` |
| LED-Zustand | `Create LED Tester sysbus.port1.led1` → `Assert LED State  true  timeout=2`, `Assert LED Is Blinking  testDuration=…  onDuration=…  offDuration=…  tolerance=…` |
| Registerwert | `Execute Command  sysbus ReadDoubleWord 0x…` und Vergleich |
| Symbolwert der Firmware | `Execute Command  sysbus ReadDoubleWord <addr aus nm>` |
| Eingang stimulieren | `Execute Command  sysbus.port1.button1 PressAndRelease` |

Einzelne Tests starten:

```bash
scripts/xmc4500/test.sh gpio-eru            # eine Komponente
scripts/xmc4500/test.sh usic -t "UART Printf"   # nur ein Test-Case (weitere Argumente gehen an renode-test)
scripts/xmc4500/test.sh all                 # alle
scripts/xmc4500/test.sh list                # welche Komponenten haben einen Test
scripts/xmc4500/test.sh debug               # GDB- und Pin-Viewer-Test
```

Voraussetzungen: gebautes Renode (`./build.sh`), Python-venv `~/.venvs/renode-xmc` (Robot Framework, psutil, …; Pfad per `XMC_VENV` änderbar),
das Firmware-Projekt (CMake, siehe unten) mit `arm-none-eabi-gcc`, `cmake` und `ninja` (bzw. `make`).

**Wo liegen die Firmwares?** Die Beispiele sind **ein** CMake-Projekt (`XMC_EXAMPLES_DIR`, z. B. `~/src/xmc4500_samples`) mit eigenem `build.sh`. Jedes Target (`GPIO_Toggle`, `UART_Printf`, …) ist ein Firmware-Image:

```bash
export XMC_EXAMPLES_DIR=$HOME/src/xmc4500_samples     # oder in scripts/xmc4500/local.env
$XMC_EXAMPLES_DIR/build.sh list                       # alle Targets
$XMC_EXAMPLES_DIR/build.sh GPIO_Toggle                # ein Target
scripts/xmc4500/build-example.sh GPIO_Toggle          # dasselbe, gibt den ELF-Pfad aus
scripts/xmc4500/build-example.sh all                  # alle Targets
scripts/xmc4500/run-example.sh GPIO_Toggle 3          # baut bei Bedarf und läuft 3 virtuelle Sekunden
```

Das ELF liegt in `$XMC_BUILD_DIR/firmware/<Target>.elf` (`XMC_BUILD_DIR` Standard: `$XMC_EXAMPLES_DIR/build`; `build.sh` nimmt es als `BUILD_DIR`). Überall, wo ein Firmware-Name steht, geht auch ein **ELF-Pfad**; eine existierende Datei wird unverändert benutzt:

```bash
scripts/xmc4500/run-example.sh ~/build/meine-firmware.elf 2
scripts/xmc4500/debug-server.sh start ~/build/meine-firmware.elf --run
```

`XMC_EXAMPLES_DIR` ist nötig für Targets, für `all` und für die Robot-Tests (sie bauen die Firmware per `build.sh <Target>`). Damit man es nicht jedes Mal setzen muss, kann man es in `scripts/xmc4500/local.env` ablegen (wird von `env.sh` gelesen, nicht versioniert): `export XMC_EXAMPLES_DIR=$HOME/src/xmc4500_samples`. Der Test `test.sh debug` nimmt sein Target aus `XMC_DEBUG_TEST_TARGET` (Standard `GPIO_Toggle`).

## Konventionen (für Entwickler und Agents)

- **Ein Branch und ein Arbeitsverzeichnis je Komponente**: `scripts/xmc4500/new-workspace.sh <slug>` klont das Verzeichnis (inkl. Build-Cache) nach `../renode-xmc-<slug>` mit Branch `xmc4500-<slug>` (Repo und Submodul). Zusammenführen mit `scripts/xmc4500/merge-workspace.sh <slug>` im Hauptverzeichnis.
- **C#-Klassen** heißen `XMC4XXX_<Name>` (z. B. `XMC4XXX_CCU4`), eine Datei je Klasse, im passenden Unterordner von `Peripherals/` (Timers, GPIOPort, UART, SPI, I2C, Miscellaneous, DMA, CAN, ADC, …). Lizenz-Header wie in den Nachbardateien.
- **Registerlayouts aus dem Reference Manual**, nicht aus dem Gedächtnis. Im Quelltext-Kommentar das Kapitel nennen. Unbekannte/ungenutzte Bits mit `WithTaggedFlag/WithTag`, benutzte Bits implementieren.
- **Status sofort, Timing grob**: Hardwareabläufe, die Firmware nur abwartet (Lock, Busy, Done), werden sofort erledigt. Zeitverhalten (Timer, PWM-Perioden, Baudrate) dort exakt, wo ein Test es beobachtet.
- **Interrupts**: Service-Request-Leitungen als `Connections`/`GPIO` ausführen und in `xmc4500.repl` mit `-> nvic@N` verdrahten (Nummern aus dem Reference Manual).
- **Gemeinsame Dateien** (`xmc4500.repl`, `Infrastructure.csproj`) nur durch kleine, additive Änderungen anfassen (eigener Block mit Kommentarzeile, keine Umformatierung), damit Merges konfliktarm bleiben. `tests/tests.yaml` pflegt der Integrator nach dem Merge.
- **Tests**: `tests/platforms/xmc4500/<slug>.robot`, Kopf mit `Resource    ${CURDIR}/xmc4500.resource`. Ein Test-Case je Beispielprogramm; eindeutige, beobachtbare Kriterien (UART-Text, LED, Registerwert), keine bloßen Sleeps.
- **Doku**: `docs/xmc4500/<slug>.md` nach [TEMPLATE.md](TEMPLATE.md).
- **Commits**: Submodul zuerst, dann Hauptrepo (Pointer + Dateien); kleine, thematische Commits mit englischer Message im Stil der bestehenden. Kein Push ohne Auftrag. Die Hersteller-ELFs nicht committen.

## Was bewusst nicht (oder nur grob) modelliert ist

- Genaues Zeitverhalten von Taktbaum und PLL (Status wird sofort gesetzt, Frequenzen kommen aus der Firmware-Rechnung).
- Analoges Verhalten (ADC-Messwerte werden vom Test vorgegeben, DAC-Ausgabe wird nur protokolliert).
- Debugger/Boot-ROM (Vektortabelle wird per `.resc` gesetzt).
- Polarität von LEDs/Buttons: aktiv-high angenommen, in der Kit-Dokumentation nicht angegeben.
