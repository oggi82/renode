---
name: renode-add-mcu
description: Add a new MCU / board platform to Renode (CPU .repl, board .repl, .resc, C# peripherals, Robot test) and bring a vendor ELF up iteratively. Use when asked to port, simulate or add a microcontroller or dev kit (e.g. XMC4500 Relax Lite Kit) to Renode.
---

# Adding an MCU to Renode, the fast way

Worked example this is distilled from: Infineon XMC4500 + Relax Lite Kit (branch `xmc4500`).
Key idea: **let the firmware tell you what to model.** Run the real ELF, find where it hangs, model exactly that, repeat.

## 0. Setup (one-time, check before doing anything else)

- `src/Infrastructure` is a **git submodule** (here: fork `oggi82/renode-infrastructure`) and is empty until
  `git submodule update --init src/Infrastructure`. All C# peripherals live there. `lib/*` submodules are needed for building.
- Build with the .NET path: `./build.sh --skip-fetch` (needs .NET SDK 8 and `dotnet tool install -g dotnet-t4`).
  Mono-only (no `mcs`/`msbuild`) does **not** build. Incremental builds take ~1 min. Redirect output to a file and
  `grep -E " error |Error\(s\)"` instead of reading it.
- Make a feature branch in **both** repos (main repo and `src/Infrastructure`); submodule commits come first, then the pointer.
- New C# files must be added by hand to `src/Infrastructure/src/Infrastructure.csproj` as
  `<Compile Include="Emulator/Peripherals/Peripherals/<Dir>/<File>.cs" />` (keep alphabetical-ish near neighbours).
  The build succeeds silently without it and the type is then "not found" in the `.repl`.

## 1. Analyse the ELF before writing anything

**Never `Read` an ELF** (dumps binary into context). Use binutils:

```
arm-none-eabi-readelf -hlS fw.elf     # entry point, segments, load (paddr) vs run (vaddr) addresses
arm-none-eabi-nm -n fw.elf            # function map
arm-none-eabi-objdump -d fw.elf > $SCRATCH/dis.txt   # then sed -n '/<func>:/,/^$/p'
```

- The **program headers give the real memory map** (stack/RAM/flash segments). Do not trust remembered memory maps;
  the XMC4500 had PSRAM at 0x10000000 and DSRAM2 at 0x30000000, not what was assumed first.
- LMA != VMA is common (XMC: loaded at 0x0C000000 uncached, runs at 0x08000000 cached). Map such aliases to **one**
  memory: `flash: Memory.MappedMemory @ { sysbus 0x08000000; sysbus 0x0C000000 }`.
- Literal-pool words (`.word 0x5000...`) in the disassembly list every peripheral base the firmware touches:
  `grep -E "\.word\s+0x(4|5)[0-9a-f]{7}"`.
- Read the vendor-lib functions that poll (`ldr ... ; lsls rX,#n ; bpl/bmi` loops). The shift count tells the polled bit
  (`lsls #31` = bit 0, `#29` = bit 2, `#18` = bit 13). Derive register offsets from the code, not memory:
  e.g. a `str` to `base+0x414` with stride 12 told us the PRSTAT/PRSET/PRCLR layout.

## 2. Platform files

- `platforms/cpus/<mcu>.repl`: `cpu: CPU.CortexM @ sysbus` with `cpuType: "cortex-m4f"`, `nvic`, memories, peripherals.
  Put in the datasheet source/confirmation as a comment. Copy structure from `platforms/cpus/stm32f4.repl`.
- `platforms/boards/<board>.repl`: `using "platforms/cpus/<mcu>.repl"` + LEDs/buttons.
- `scripts/single-node/<board>.resc`: `mach create`, `LoadPlatformDescription`, `showAnalyzer`, a `reset` macro with
  `sysbus LoadELF $bin` and (no boot ROM!) `cpu VectorTableOffset <flash base>`.
- If there is no boot ROM, check that Renode logs `cpu: Setting initial values: PC = ..., SP = ...` matching the ELF.

## 3. The iteration loop (this is the whole workflow)

Scratch script `t.resc`: `$bin=@/abs/fw.elf` then `include @.../<board>.resc`. Run headless:

```
timeout 90 ./renode --disable-xwt --console --plain \
  -e "include @$S/t.resc; emulation RunFor '0.05'; quit" > $S/run.log 2>&1
grep -v "INFO\] \(sysbus: Loading\|Machine\|System bus\|Including\|Loaded\|cpu: Setting\)" $S/run.log | cut -c1-200
```

Gotchas: **always** bound it with `timeout` and `RunFor` (a hang floods the log; pipe through `sort | uniq -c`).
Never run a bare `cat > file` in a Bash call without a heredoc (it waits on stdin and times out).
Useful signals in the log:

- `ReadDoubleWord from non existing peripheral at 0x...` -> next peripheral to add. Group addresses with
  `grep -o ... | sort | uniq -c`; a count of tens/thousands on one address is the polling loop that hangs boot.
- `sysbus.cpu LogFunctionNames true` shows which firmware function is spinning.
- `usicX: Unhandled write to offset ...  Tags: ...` -> a tagged (unimplemented) bit the firmware really uses.
  Turn those tags into plain `WithFlag/WithValueField` once seen being written, so the log stays clean.

Typical bring-up order for Cortex-M MCUs: **clock/system control (SCU/RCC) -> GPIO -> UART -> timers -> rest.**
The clock unit is almost always the first blocker (oscillator stable, PLL lock, hibernate/power domain handshakes).

**Interrupts never arrive (SysTick pending in ICSR, handler never runs)?** The NVIC block in the cpu `.repl` needs
`IRQ -> cpu@0` (see `stm32f4.repl`). Without it the NVIC marks exceptions pending but no CPU is attached to the line.
Also give the NVIC the right `priorityMask` (implemented priority bits, XMC4500: 0xFC) and keep its SysTick frequency
equal to the core clock the firmware configures (XMC4XXX_SCU updates `nvic.Frequency` from the clock registers).

## 4. Writing peripherals (C#, Renode idioms)

- Simple register block: `BasicDoubleWordPeripheral, IKnownSize`, `Registers.X.Define(this, reset, name:).WithFlag/WithValueField(...)`.
  Registers enum is `private enum Registers : long`; `(Registers)((long)Registers.X + 4 * i)` or `Registers.X + 4*i` for arrays.
- If the class derives from something else (UARTBase, BaseGPIOPort) implement `IDoubleWordPeripheral` and
  `IProvidesRegisterCollection<DoubleWordRegisterCollection>` with a `RegistersCollection` property so `.Define(this)` works.
- **STAT/SET/CLR triples** (Infineon style, also common elsewhere): keep the STAT `DoubleWordRegister`, SET/CLR write
  callbacks do `status.Value |= v` / `&= ~v` (`Value` is settable and bypasses callbacks).
- Async hardware status: model it **instantly** and derive from control bits via `valueProviderCallback`
  (PLL lock = `!powerDown`, mirror-update-busy = 0, TX done = set immediately). Good enough for firmware to proceed.
- GPIO ports: `BaseGPIOPort`, `Connections[pin].Set(...)` for outputs, `OnGPIO` for inputs. Constructor params
  (`numberOfPins`, reset values) are set as properties in the `.repl`.
- UART: `UARTBase` + `TransmitCharacter`, `TryGetCharacter`, `CharWritten()` hook for RX; expose service-request lines as
  `INumberedGPIOOutput.Connections` and wire with `[0-5] -> nvic@[84-89]` in the `.repl`.
- Pure storage stand-in for an unneeded block: `Memory.ArrayMemory @ sysbus <addr>` with `size:`.
- Match license header/year style of neighbours (`Copyright (c) 2010-2025 Antmicro`, MIT).

## 5. Test and finish

- Robot test in `tests/platforms/<Board>.robot`, modelled on `tests/platforms/STM32F4_Discovery.robot`
  (`Create Terminal Tester sysbus.<uart>`, `Wait For Line On Uart`). Upstream wants the ELF on `dl.antmicro.com`;
  for a private fork a repo-relative or local path is fine.
- Run: `./renode-test tests/platforms/<Board>.robot`. On Python 3.14 the pinned `psutil==5.9.3` from
  `tests/requirements.txt` does not build: use a venv outside the repo with `psutil` (>=7), `robotframework==6.1`,
  `retryfailed`, `pyyaml`, `telnetlib3` and run `PATH=<venv>/bin:$PATH ./renode-test ...`.
- New tests may need an entry in `tests/tests.yaml`.
- CHANGELOG.rst is organised per release and the current section may already be published; ask before adding a line.
- Commit submodule first, then main repo (pointer + platform files). Do **not** commit the vendor ELF. Do not push without being asked.
- Upstream also expects a CHANGELOG.rst line for new peripherals/platforms.

## Parallel work on many components

`scripts/xmc4500/new-workspace.sh <slug>` clones the checkout incl. build outputs (2.2 GB, incremental builds) to
`../renode-xmc-<slug>` with branches `xmc4500-<slug>` in repo and submodule; `merge-workspace.sh <slug>` merges back.
Run `scripts/xmc4500/run-example.sh <Example> <secs>` for quick looks and `scripts/xmc4500/test.sh <slug>` for tests.
See `docs/xmc4500/README.md` for conventions.

### Lessons from running 11 component agents in parallel

- Authoritative sources are in the vendor lib shipped with the examples: CMSIS header (`XMC4500.h`: register structs, bit
  positions, `IRQn_Type`) and the peripheral library sources. Prefer them over memory and the PDF; they exposed wrong
  offsets/reset values in the first hand-made models (HDSET/HDCLR swapped, SLEEPCR offset, PLL ready bits, BRG fields).
- Give every component its own clone (`new-workspace.sh`) and branch; merge with `merge-workspace.sh` then
  `resolve-repl-conflict.sh <test>` (keeps both sides of additive `.repl` blocks). Hot spots for real conflicts: the shared
  SCU class and `xmc4500.repl`. Let the owning agent resolve content conflicts in its own branch (merge main into it), then fast-forward.
- **A second `.repl` block for an object REPLACES earlier connections of the same source** (`ccu40: [0-1] -> dlr@..` removed
  the `-> nvic@..` wiring and silently killed interrupts). Put all targets in one line: `[0-1] -> nvic@[44-45] | dlr@[30-31]`.
- Running the full robot suite while several builds are running makes Renode miss its 1-minute startup window
  ("Connection refused" in `Import Library Remote`). It is load, not the model: rerun suites singly or when the machine is idle.
- Subagents share the scratchpad directory and overwrite each other's `.resc`; tell them to use a private directory.
- Long timer tests (millions of events per virtual second) run 50x slower than real time: shorten them by setting counters
  near the final value through register writes, and say so in the test.
- `tests/tests.yaml` is sectioned: insert new test files after the last existing `xmc4500` line, never append at EOF.
- API usage limits stop all running agents at once; resume them with SendMessage, and make them commit after every working step.

## Known unknowns / lessons from the XMC4500 run

- Register layouts were reconstructed from disassembly + memory of the vendor lib, not from the reference manual.
  Mark unverified names/reset values in comments and ask the user for the manual/examples when more peripherals are needed.
- IRQ numbers (e.g. USIC0 SR0-5 = NVIC 84-89) came from memory; verify against the CMSIS header (`XMC4500.h`) when available.
- Peripheral clock for baud-rate calculation is a constructor parameter, not derived from the SCU model.
