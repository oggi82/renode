*** Settings ***
Resource                      ${CURDIR}/xmc4700.resource

*** Keywords ***
Read Number
    [Arguments]               ${command}
    ${out}=                   Execute Command  ${command}
    ${value}=                 Evaluate  int($out.strip().split()[-1], 16)
    [Return]                  ${value}

*** Test Cases ***
Should Capture Timer Value At Both Edges Of The PWM Signal
    [Documentation]           CCU8_Capture: slice 1 captures its timer (prescaler 1) at the rising (CV1) and falling edge (CV3) of ST of slice 0; after shortening the PWM to PR 1000 / CR1 500 the signal is high for 501 ticks of prescaler 2048 (slice clock 72 MHz), i.e. 501*2048 modulo the capture period 65501.
    ${uart}=                  Create XMC4700 Machine With UART Tester  CCU8_Capture
    # shorten the PWM (PR 1000, CR1 500) to keep the run short: stop slice 0, clear it, reload through the shadow registers, restart
    Execute Command           emulation RunFor "0.01"
    Execute Command           sysbus WriteDoubleWord 0x40020110 3
    Execute Command           sysbus WriteDoubleWord 0x40020134 1000
    Execute Command           sysbus WriteDoubleWord 0x4002013C 500
    Execute Command           sysbus WriteDoubleWord 0x40020010 1
    Execute Command           sysbus WriteDoubleWord 0x4002010C 1
    Start Emulation
    ${rise}=                  Wait For Line On Uart  Rising edge:\\d+  timeout=30  treatAsRegex=true
    ${fall}=                  Wait For Line On Uart  Falling edge:\\d+  timeout=30  treatAsRegex=true
    ${rise_value}=            Evaluate  int($rise.Line.split(':')[-1])
    ${fall_value}=            Evaluate  int($fall.Line.split(':')[-1])
    ${difference}=            Evaluate  ($fall_value - $rise_value) % 65501
    ${expected}=              Evaluate  (501 * 2048) % 65501
    Should Be True            abs(${difference} - ${expected}) <= 2  msg=capture difference ${difference} (rising ${rise_value}, falling ${fall_value})

Should Vary Duty Cycle Of Symmetric And Asymmetric PWM
    [Documentation]           CCU8_PWM: center aligned, PR 65000 at a 72 MHz slice clock (prescaler 2 of 144 MHz) gives a 1.81 ms period; the period match interrupt counts 50 periods (about 90 ms) per step, so the compare value is 0 until 0.18 s, 2500 until 0.27 s, 5000 until 0.36 s. Compare 2500 gives ST1 duty 2500/65000 (3.85%) on the symmetric slice; the asymmetric slice follows at 5000 (7.7%).
    Create XMC4700 Machine    CCU8_PWM
    Execute Command           machine LoadPlatformDescription @${CURDIR}/ccu8_out_leds.repl
    ${symmetric}=                    Create LED Tester  sysbus.port2.out21Led
    ${asymmetric}=                    Create LED Tester  sysbus.port2.out31Led
    Assert LED Duty Cycle     testDuration=0.1  expectedDutyCycle=0  tolerance=0.01  pauseEmulation=true  testerId=${symmetric}
    # the compare value is 2500 between 0.18 s and 0.27 s, then 5000 between 0.27 s and 0.36 s
    Execute Command           emulation RunFor "0.1"
    Assert LED Duty Cycle     testDuration=0.05  expectedDutyCycle=0.0385  tolerance=0.005  pauseEmulation=true  testerId=${symmetric}
    Execute Command           emulation RunFor "0.05"
    Assert LED Duty Cycle     testDuration=0.05  expectedDutyCycle=0.0769  tolerance=0.005  pauseEmulation=true  testerId=${asymmetric}
    ${period}=                Read Number  sysbus.ccu80 ReadDoubleWord 0x330
    Should Be Equal As Integers  ${period}  65000

Should Generate Complementary Outputs With Dead Time
    [Documentation]           CCU8_PWM_Complementary: edge aligned, prescaler 2, PR 720, CR1 360, dead time 22 ticks on both edges: OUT20 is high for (721-360-22)/721, OUT21 (inverted) for (360-22)/721, so the outputs are never high together.
    Create XMC4700 Machine    CCU8_PWM_Complementary
    Execute Command           machine LoadPlatformDescription @${CURDIR}/ccu8_out_leds.repl
    ${high}=                    Create LED Tester  sysbus.port2.out20Led
    ${low}=                    Create LED Tester  sysbus.port2.out21Led
    Execute Command           emulation RunFor "0.001"
    Assert LED Duty Cycle     testDuration=0.01  expectedDutyCycle=0.4702  tolerance=0.003  pauseEmulation=true  testerId=${high}
    Assert LED Duty Cycle     testDuration=0.01  expectedDutyCycle=0.4688  tolerance=0.003  pauseEmulation=true  testerId=${low}
    ${dtc}=                   Read Number  sysbus.ccu80 ReadDoubleWord 0x34C
    Should Be Equal As Integers  ${dtc}  0xD
    ${dc1r}=                  Read Number  sysbus.ccu80 ReadDoubleWord 0x350
    Should Be Equal As Integers  ${dc1r}  0x1616

Should Toggle LED Once Per Period Match Interrupt
    [Documentation]           CCU8_Timer: slice 0 of CCU80 (prescaler 4096 of 144 MHz, PR 35155, 1.0 s) raises a period match; main toggles LED1 on each match.
    Create XMC4700 Machine    CCU8_Timer
    Create LED Tester         sysbus.port5.led1
    Assert LED Is Blinking    testDuration=4  onDuration=1.0  offDuration=1.0  tolerance=0.01  pauseEmulation=true

Should Count With Concatenated 32 Bit Timer
    [Documentation]           CCU8_Timer_Concatenation: slice 2 (PR 144 at 144 MHz, so 145 cycles per tick, 993 counts per ms) clocks slices 0 and 1 (32 bit counter). The count rate and the carry into the high slice are checked, the counter is moved close to one million counts to keep the run short.
    Create XMC4700 Machine    CCU8_Timer_Concatenation
    Create LED Tester         sysbus.port5.led1
    Execute Command           emulation RunFor "0.005"
    ${low}=                   Read Number  sysbus.ccu80 ReadDoubleWord 0x170
    Should Be True            ${low} > 4000 and ${low} < 5000  msg=low slice ${low} after 5 ms
    Assert LED State          false  timeout=0
    # stop both slices, move the counter to 0xFFF0 and let it run over the 16 bit boundary
    Execute Command           sysbus WriteDoubleWord 0x40020110 1
    Execute Command           sysbus WriteDoubleWord 0x40020210 1
    Execute Command           sysbus WriteDoubleWord 0x40020170 0xFFF0
    Execute Command           sysbus WriteDoubleWord 0x40020270 0
    Execute Command           sysbus WriteDoubleWord 0x4002010C 1
    Execute Command           sysbus WriteDoubleWord 0x4002020C 1
    Execute Command           emulation RunFor "0.001"
    ${high}=                  Read Number  sysbus.ccu80 ReadDoubleWord 0x270
    ${low}=                   Read Number  sysbus.ccu80 ReadDoubleWord 0x170
    Should Be Equal As Integers  ${high}  1
    # 1 ms = 993 counts (slice 2 period 144 is 145 cycles of 144 MHz)
    Should Be True            ${low} > 0xFFF0 + 989 - 65536 and ${low} < 0xFFF0 + 997 - 65536  msg=low slice ${low}
    Assert LED State          false  timeout=0
    # jump above reference + 1000000: the firmware sees the elapsed time and toggles the LED
    Execute Command           sysbus WriteDoubleWord 0x40020110 1
    Execute Command           sysbus WriteDoubleWord 0x40020210 1
    Execute Command           sysbus WriteDoubleWord 0x40020170 0x4240
    Execute Command           sysbus WriteDoubleWord 0x40020270 0x10
    Execute Command           sysbus WriteDoubleWord 0x4002010C 1
    Execute Command           sysbus WriteDoubleWord 0x4002020C 1
    Execute Command           emulation RunFor "0.001"
    Assert LED State          true  timeout=0

Should Start Both Units When The ERU Trigger Arrives
    [Documentation]           CCU8_Timer_Synchronous_Start: CCU80 and CCU81 slice 0 (prescaler 4096, PR 35155 at 144 MHz, 1.0 s) run from the start, but their interrupts (IRQ 61 and 65) are only enabled by the ERU1 interrupt after a falling edge on P1.15 (ERU1.1A0); the period matches that fired meanwhile are then served (LED1 on, LED2 off), and each later period match toggles both.
    Create XMC4700 Machine    CCU8_Timer_Synchronous_Start
    ${led1}=                    Create LED Tester  sysbus.port5.led1
    ${led2}=                    Create LED Tester  sysbus.port5.led2
    Execute Command           emulation RunFor "3"
    # both timers ran for more than one period, but their interrupts are still disabled in the NVIC
    Assert LED State          false  timeout=0  testerId=${led1}
    Assert LED State          true  timeout=0  testerId=${led2}
    # the ERU1 input is P1.15 (ERU1.1A0, falling edge, see README): the sample configures it as a push-pull output held low,
    # so the falling edge is produced by writing the output (set, then reset via OMR)
    Execute Command           sysbus WriteDoubleWord 0x48028104 0x8000
    Execute Command           emulation RunFor "0.001"
    Execute Command           sysbus WriteDoubleWord 0x48028104 0x80000000
    # the period matches that fired while the interrupts were disabled are served now: each LED toggles once
    Execute Command           emulation RunFor "0.1"
    Assert LED State          true  timeout=0  testerId=${led1}
    Assert LED State          false  timeout=0  testerId=${led2}
    # the next period match (4 s) toggles both LEDs back
    Execute Command           emulation RunFor "1.5"
    Assert LED State          false  timeout=0  testerId=${led1}
    Assert LED State          true  timeout=0  testerId=${led2}

Should Print VADC Result Triggered By The CCU8 Period Match
    [Documentation]           CCU8_TRIGGERED_VADC_MEASUREMENT: CCU80 SR0 (period match every 0.5 s) is VADC gating input M, selected as trigger of the queue; the result is printed and drives LED1 (on for results >= 2047).
    Create XMC4700 Machine With UART Tester  CCU8_TRIGGERED_VADC_MEASUREMENT
    Create LED Tester         sysbus.port5.led1
    Execute Command           sysbus.vadc SetVoltage 0 0 3.0
    Start Emulation
    Wait For Line On Uart     ADC VALUE: 3723  timeout=5
    Assert LED State          true  timeout=1
    Execute Command           sysbus.vadc SetVoltage 0 0 0.5
    Wait For Line On Uart     ADC VALUE: 620  timeout=5
    Assert LED State          false  timeout=1
