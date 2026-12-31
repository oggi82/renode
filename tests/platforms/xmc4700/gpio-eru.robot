*** Settings ***
Resource                      ${CURDIR}/xmc4700.resource

*** Variables ***
${NVIC_ISER0}                 0xE000E100
# PORT5 (LED1 on P5.9, LED2 on P5.8) at 0x48028500; OMR at +0x04, IOCR2 (pins 8-11) at +0x18, IN at +0x24
${PORT5_IOCR2}                0x48028518
${PORT5_OMR}                  0x48028504
${PORT5_IN}                   0x48028524
# ERU1 is the ERU of the external signal (P1.15 -> ERU1.1A0); ERU0 EXICON1 holds the status flag of channel 1
${ERU0_EXICON1}               0x50004814
# ERU0 input A1 of channel 1 (ERU0.1A1) is SCU.HIB_SR0, numbered channel*8 + 1
${ERU0_1A1}                   9
# PORT1 OMR at +0x04: set bit 15 (PS15) and reset bit 15 (PR15 = bit 31)
${PORT1_OMR}                  0x48028104

*** Keywords ***
Run For
    [Arguments]               ${seconds}
    Execute Command           emulation RunFor "${seconds}"

Read Word
    [Arguments]               ${address}
    ${value}=                 Execute Command  sysbus ReadDoubleWord ${address}
    [Return]                  ${value.strip()}

Symbol Value
    [Documentation]           Reads the 32 bit variable with the given name from the firmware.
    [Arguments]               ${symbol}
    ${address}=               Execute Command  sysbus GetSymbolAddress "${symbol}"
    ${value}=                 Read Word  ${address.strip()}
    ${number}=                Convert To Integer  ${value}
    [Return]                  ${number}

Wait For NVIC Interrupt Enabled
    [Documentation]           The examples enable their interrupt last, right before the endless loop. Needs a running emulation.
    [Arguments]               ${irq}
    Wait Until Keyword Succeeds  20x  0.2s  NVIC Interrupt Is Enabled  ${irq}

NVIC Interrupt Is Enabled
    [Arguments]               ${irq}
    ${enabled}=               Read Word  ${NVIC_ISER0}
    ${set}=                   Evaluate  (int($enabled, 16) >> ${irq}) & 1
    Should Be Equal As Integers  ${set}  1

*** Test Cases ***
GPIO Toggle Blinks LED1 With 0.5 Hz
    [Documentation]           GPIO_Toggle: P5.9 (LED1) is configured as output and toggled with XMC_GPIO_ToggleOutput (Pn_OMR) once a second from SysTick.
    Create XMC4700 Machine    GPIO_Toggle
    Create LED Tester         sysbus.port5.led1  defaultTimeout=2
    Start Emulation
    Assert LED Is Blinking    testDuration=6  onDuration=1  offDuration=1  tolerance=0.1  pauseEmulation=true

GPIO Port Registers Set Reset And Toggle LED1
    [Documentation]           Plain register accesses on PORT5: pin 9 as push-pull output, OMR set and reset drive the pad (LED1) and the input register mirrors the output.
    Create XMC4700 Machine    Empty_XMC_App
    Create LED Tester         sysbus.port5.led1  defaultTimeout=2
    Execute Command           sysbus WriteDoubleWord ${PORT5_IOCR2} 0x8000
    Execute Command           sysbus WriteDoubleWord ${PORT5_OMR} 0x200
    ${v}=                     Read Word  ${PORT5_IN}
    Should Be Equal As Integers  ${v}  0x200  base=16
    Assert LED State          true  timeout=0.1
    # reset of pin 9 is bit 16 + 9 of OMR
    Execute Command           sysbus WriteDoubleWord ${PORT5_OMR} 0x2000000
    ${v}=                     Read Word  ${PORT5_IN}
    Should Be Equal As Integers  ${v}  0x0  base=16
    Assert LED State          false  timeout=0.1

ERU Extint Toggles LED1 On Every Event Of ERU1 Channel 1
    [Documentation]           ERU_EXTINT: P1.15 feeds ERU1.1A0; the event is the falling edge (ETL FE), the ERU1_0 handler toggles LED1.
    ...                       The sample configures P1.15 as a push-pull output (cycfg_pins.c), so the edges are produced by writing P1_OMR (set, then reset).
    ...                       The ETL status flag is set by the falling edge and cleared by hardware (LD) on the rising edge. The sample enables pattern change events (GEEN),
    ...                       and the reference manual (ERU, OGU trigger combination) raises a trigger on every pattern change, so the rising edge that clears the flag also
    ...                       runs the handler. This follows the manual; the board behaviour is not verified here.
    Create XMC4700 Machine    ERU_EXTINT
    Create LED Tester         sysbus.port5.led1  defaultTimeout=2
    Start Emulation
    Wait For NVIC Interrupt Enabled  5
    Assert LED State          false  timeout=0.1
    # the first rising edge does not change the status flag (it is still clear): no event
    Execute Command           sysbus WriteDoubleWord ${PORT1_OMR} 0x8000
    ${count}=                 Symbol Value  interrupt_event_count
    Should Be Equal As Integers  ${count}  0
    Assert LED State          false  timeout=0.1
    # falling edge: the flag is set, the pattern changes, the handler toggles LED1
    Execute Command           sysbus WriteDoubleWord ${PORT1_OMR} 0x80000000
    Assert LED State          true  timeout=1
    ${count}=                 Symbol Value  interrupt_event_count
    Should Be Equal As Integers  ${count}  1
    # rising edge: the flag is cleared by hardware, the pattern changes again, the handler runs again
    Execute Command           sysbus WriteDoubleWord ${PORT1_OMR} 0x8000
    Assert LED State          false  timeout=1
    ${count}=                 Symbol Value  interrupt_event_count
    Should Be Equal As Integers  ${count}  2
    # falling edge again
    Execute Command           sysbus WriteDoubleWord ${PORT1_OMR} 0x80000000
    Assert LED State          true  timeout=1
    ${count}=                 Symbol Value  interrupt_event_count
    Should Be Equal As Integers  ${count}  3

ERU HIB IO Stops Blinking On Falling Edge At ERU0 Input 1A1
    [Documentation]           ERU_HIB_IO: LED1 blinks until the ERU0 status flag FL of channel 1 is set by a falling edge of ERU0.1A1 (SCU.HIB_SR0).
    ...                       The hibernate domain pin (HIB_IO_1) is not modelled on this path; the edge is injected at the ERU input instead.
    Create XMC4700 Machine    ERU_HIB_IO
    Create LED Tester         sysbus.port5.led1  defaultTimeout=2
    Start Emulation
    Assert LED Is Blinking    testDuration=4  onDuration=0.5  offDuration=0.5  tolerance=0.1  pauseEmulation=true
    ${flag}=                  Read Word  ${ERU0_EXICON1}
    ${fl}=                    Evaluate  int($flag, 16) & 0x80
    Should Be Equal As Integers  ${fl}  0
    # a rising edge alone does not set the flag (falling edge detection), the falling edge does
    Execute Command           sysbus.eru0 OnGPIO ${ERU0_1A1} true
    ${flag}=                  Read Word  ${ERU0_EXICON1}
    ${fl}=                    Evaluate  int($flag, 16) & 0x80
    Should Be Equal As Integers  ${fl}  0
    Execute Command           sysbus.eru0 OnGPIO ${ERU0_1A1} false
    ${flag}=                  Read Word  ${ERU0_EXICON1}
    ${fl}=                    Evaluate  int($flag, 16) & 0x80
    Should Be Equal As Integers  ${fl}  128
    # the main loop stops toggling: LED1 keeps its level
    ${before}=                Execute Command  sysbus.port5.led1 State
    Run For                   1.2
    ${after}=                 Execute Command  sysbus.port5.led1 State
    Should Be Equal           ${after}  ${before}
