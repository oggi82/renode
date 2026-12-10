*** Settings ***
Library                       OperatingSystem
Library                       Process

*** Variables ***
# Directory of the firmware sources (the CMake project with build.sh), set by the XMC_EXAMPLES_DIR environment
# variable (no default; scripts/xmc4500/test.sh takes it from scripts/xmc4500/local.env as well).
# The firmware build directory is XMC_BUILD_DIR (default: $XMC_EXAMPLES_DIR/build).
${XMC_EXAMPLES_DIR}           %{XMC_EXAMPLES_DIR=}
${XMC_RESC}                   scripts/single-node/xmc4500_relax_lite_kit.resc
${XMC_UART}                   sysbus.usic0ch0

*** Keywords ***
Build Example
    [Documentation]           Builds the firmware target with ./build.sh <target> in XMC_EXAMPLES_DIR and returns the path of its ELF. An ELF path given instead of a target is returned as it is.
    [Arguments]               ${example}
    ${is_elf}=                Run Keyword And Return Status  File Should Exist  ${example}
    Return From Keyword If    ${is_elf}  ${example}
    Should Not Be Empty       ${XMC_EXAMPLES_DIR}  msg=Set XMC_EXAMPLES_DIR to the directory with the firmware sources (build.sh)
    ${build_dir}=             Get Environment Variable  XMC_BUILD_DIR  default=${XMC_EXAMPLES_DIR}/build
    ${result}=                Run Process  ${XMC_EXAMPLES_DIR}/build.sh  ${example}  env:BUILD_DIR=${build_dir}  cwd=${XMC_EXAMPLES_DIR}
    Should Be Equal As Integers  ${result.rc}  0  msg=Building ${example} failed:\n${result.stdout}\n${result.stderr}
    ${elf}=                   Set Variable  ${build_dir}/firmware/${example}.elf
    File Should Exist         ${elf}  msg=No ELF produced by ${example}
    [Return]                  ${elf}

Create XMC4500 Machine
    [Documentation]           Builds the example, creates the Relax Lite Kit machine and loads the example ELF.
    [Arguments]               ${example}
    ${elf}=                   Build Example  ${example}
    Execute Command           set bin @${elf}
    Execute Command           include @${XMC_RESC}

Create XMC4500 Machine With UART Tester
    [Documentation]           As above, plus a terminal tester on USIC0 channel 0 (the on-board debugger UART).
    [Arguments]               ${example}  ${uart}=${XMC_UART}
    Create XMC4500 Machine    ${example}
    ${tester}=                Create Terminal Tester  ${uart}
    [Return]                  ${tester}
