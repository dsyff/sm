# Electronic breakout box: 4 measurement pins by 8 device pins

This folder contains the [MATLAB instrument](instrument_breakoutBox4x8.m) and
its [Arduino sketch](arduino/breakout_box_4x8/breakout_box_4x8.ino). The controller
is a classic 5 V ATmega328P Nano-compatible board. The installed prototype was
identified on COM3 through an FTDI USB serial adapter.

The PCB has 32 independently controllable crosspoints, hence `2^32` possible
contact configurations. **The current software deliberately supports only one
device contact, or float, per measurement pin: `9^4 = 6561` configurations.**
The final section specifies a possible unrestricted extension; those proposed
commands are not implemented by the delivered firmware or instrument.

## Current MATLAB use

Enable `BreakoutBox4x8_Use` in a working copy of the [main demo](../../../demos/demo.m)
and set `BreakoutBox4x8_COM`. Its recipe uses friendly instrument name
`BreakoutBox4x8`, handle `handle_BreakoutBox4x8`, and short rack channel names
`M1` through `M4`, `M`, and `nPins`. With the default eight pins, use `smset("M1", -1)` to select
device contact 7, `smset("M", [1 6 2 5])` to set all four destinations, or
`smget("M")` to read them. `smset("M", zeros(4,1))` floats all four pins.
The distributed main demo leaves the instrument disabled and contains its
setup block. To use the saved circuit scan from the main demo, also enable
`counter_Use` for its outer-loop `count` channel.

The separate [401-circuit setup demo](../../../demos/demo_breakoutBox4x8_401.m)
loads variable `scan` from its companion
[saved scan definition](../../../demos/demo_breakoutBox4x8_401_scan.mat).
Its recipe enables both `BreakoutBox4x8_Use` and `counter_Use`.
It prepares the connection and scan without starting acquisition; the
`engine.run` line is commented out. Start from the GUI or run that line when
ready. The saved scan has an eight-point inner loop with editable linear
ranges M1=`[1 8]`, M2=`[6 13]`, M3=`[2 9]`, and M4=`[5 12]`, in
`[S D A B]` order. The outer loop sets `count` from `[1 401]` with 401 points,
using the existing `instrument_counter`. This repeats the circuit 401 times,
giving 3208 routing points, each reading `M`. There are no finish/cancel
set actions: completion, cancellation and acquisition errors leave the last
connections in place.
The ranges use numeric `[start end]` entries in `setchanranges`.
The scan uses scalar M1...M4 setters because GUI scan set channels are scalar;
direct rack calls and `smset` support the four-element `M` setter.
The scan definition is stored in the MAT file; the main demo does not construct
this scan inline.

After recipe setup, use the rack-backed commands:

```matlab
smset("M1", -1);            % measurement 1 -> device 7
smset("M2", 9);             % measurement 2 -> device 1
smset("M", [1 6 2 5]);     % one command updates all four rows
destinations = smget("M");  % 4-by-1 destinations; NaN means unknown after reset
% Only when intentionally floating all four rows:
% smset("M", zeros(4,1));
```

| Instrument and default rack channel | Current meaning |
|---|---|
| `M1` ... `M4` | Finite, exactly representable integer; literal 0=float, nonzero values wrap over device contacts 1...`nPins` |
| `M` | Set a four-element row or column vector in `[M1 M2 M3 M4]` order using the same rule elementwise; read the canonical column vector `[M1; M2; M3; M4]`, each 0...8 or NaN when unknown |
| `nPins` | Number of device pins to wrap over, an integer from 1 through 8; defaults to 8 for each new MATLAB instrument instance |

For a device wired to contacts 1 through 6, use `smset("nPins", 6)` before
setting routes. Then 7 selects 1, -1 selects 5, and both 6 and -6 select 6.
Only literal zero floats a measurement pin. Read the setting with `smget("nPins")`.
Setting `nPins` sends no USB command. If a row was on contact 8 it stays there
and reads back as 8 until explicitly set again. Setcheck verifies the destination
acknowledged at the time of the write. The saved eight-position scan is unchanged;
for a shorter circuit, also adjust the inner point count and endpoints in the GUI.

After a controller reset, the latching contacts remain untouched but their
positions are unknown to firmware. Reads return NaN for each unknown row;
NaN never means float and cannot be written as a destination. An explicit
nonzero set first closes the requested contact, waits for its pulse and margin,
then opens other possible contacts in that row. Untargeted rows are untouched.
This establishes known state without requiring an all-float reset.
If a previously set row becomes unknown during setcheck, the driver raises
`UnknownState` so rack retries can fail promptly instead of polling indefinitely.

Different measurement pins may select the same device contact. Each measurement
pin has at most one selected device contact at steady state. During a change it
briefly connects to both the old and new contacts, as requested.

For circular eight-contact devices, assign M1=S, M2=D, M3=A, M4=B and number the
device contacts consecutively around the rim. The user-defined starting
geometry is `[S D A B] = [1 6 2 5]`. Each step advances all four choices by
one contact in the direction of increasing contact numbers. Nonzero values
beyond 8 wrap to the next contact without passing through float, so the linear
ranges above preserve the contact offsets at every step.

Every route SET consumes the firmware's completion acknowledgment, even with
`requireSetCheck=false`. With setcheck enabled, a separate query compares the
stored destinations with the previously acknowledged targets. Readback means
**firmware-commanded state with verified shift-chain communication**, not
measured electrical contact continuity. The PCB has no contact feedback.

The example scan acquires routing state. A transport measurement also needs
voltage/current channels and their settling time. Keep excitation at zero for
wiring validation: make-before-break joins the old and new device contacts,
and some route changes can temporarily join source and drain.

## Hardware sources and scope of verification

Hardware files live outside this repository at
`C:\Users\Thomas\Documents\PhD\Active projects\Electronic breakout box`:

- [v2 PCB](<C:/Users/Thomas/Documents/PhD/Active projects/Electronic breakout box/v2/8x4_proto.kicad_pcb>) is the complete pad/net/routing reference used below.
- [v2 BOM](<C:/Users/Thomas/Documents/PhD/Active projects/Electronic breakout box/v2/BOM_8x4_proto_SMD.csv>) identifies the fitted design parts.
- [v1 PCB](<C:/Users/Thomas/Documents/PhD/Active projects/Electronic breakout box/v1/8x4_proto.kicad_pcb>) has the same control/coil mapping; its coaxial shield wiring differs.
- [Project index and validation records](<C:/Users/Thomas/Documents/PhD/Active projects/Electronic breakout box/README.md>) locate firmware copies, original controller backups, logs and scan data.

The saved hierarchical schematic lacks its subsheets, so it cannot replace the
complete PCB as the wiring reference. The mappings below were traced from PCB
pads and nets; the ADC divider's routed connection was also checked. The
prototype's USB protocol, digital shift-chain echo and returned route sequences
were exercised. Contact continuity, contact resistance, actual bounce and
sample transport were not independently measured.

## Relays and complete crosspoint mapping

There are 32 Panasonic `TX2SA-LT-5V-TH-Z` dual-coil latching relays and eight TI
`TPIC6B595DWR` shift-register sink drivers. Each relay provides one used signal
crosspoint. Its second contact pole is unused.

| Relay pin | PCB connection and function |
|---|---|
| 1 | +5V_COIL, positive SET coil terminal |
| 12 | SET coil sink; energizing 1-to-12 closes signal contacts 4-to-5 |
| 6 | +5V_COIL, positive RESET coil terminal |
| 7 | RESET coil sink; energizing 6-to-7 opens signal contacts 4-to-5 |
| 4, COM1 | Device-side `OUT1` ... `OUT8` center conductor |
| 5, NO1 | Measurement-side `IN1` ... `IN4` center conductor |
| 3, NC1 | Unconnected |
| 8, 9, 10 | Unused second pole |

The exact relay reference for measurement `m=1...4` and device `d=1...8` is
`Ki(8*(m-1)+d)`:

| Measurement / PCB input | Device 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| M1 / IN1 | Ki1 | Ki2 | Ki3 | Ki4 | Ki5 | Ki6 | Ki7 | Ki8 |
| M2 / IN2 | Ki9 | Ki10 | Ki11 | Ki12 | Ki13 | Ki14 | Ki15 | Ki16 |
| M3 / IN3 | Ki17 | Ki18 | Ki19 | Ki20 | Ki21 | Ki22 | Ki23 | Ki24 |
| M4 / IN4 | Ki25 | Ki26 | Ki27 | Ki28 | Ki29 | Ki30 | Ki31 | Ki32 |

Latching contacts retain their positions after coil current stops and can
retain them across power loss. Zero coil-drive bytes mean **no energized
coils**, not necessarily open contacts. Both coils of the same relay must never
be energized together.

## Controller pins, power and shields

| Function | Nano pin | PCB details |
|---|---|---|
| RCK storage latch | D10 / SS | J3 pad 13, R3=33 ohm, `CONN_MCU_LATCH` |
| Serial input | D11 / MOSI | J3 pad 14, R2=33 ohm, `CONN_MCU_DATA` |
| Last serial output | D12 / MISO | J3 pad 15, `CONN_MCU_READ` |
| SRCK shift clock | D13 / SCK | J2 pad 1, R4=33 ohm, `CONN_MCU_CLOCK` |
| Active-low output enable | A2 | J2 pad 6; R6=10 kohm pulls `/G` high to +5V_LOGIC |
| Half coil rail | A0 | J2 pad 4; midpoint of R7 and R8 |
| SRCLR | No MCU pin | R5=10 kohm pulls `SR_SRCLR` high to +5V_LOGIC |

J1 pin 1 supplies the board through F1 (`1206L050/15YR`, 0.5 A hold PPTC) and
D1 (`SS14`); J1 pin 2 is ground. Both `MC7805BDTRKG` regulators take their input
from D1's cathode. IC1 output pin 3 feeds `+5V_COIL`; IC2 output pin 3 feeds
`+5V_LOGIC`. The tested board used a 12 V input. Nano J2 pad 12 (+5V) connects to
the logic rail; its VIN pad is unconnected. USB communication can therefore
work when the separate coil rail is inadequate.

R7=10 kohm connects +5V_COIL to A0 and R8=10 kohm connects A0 to ground. The
firmware accepts A0 counts 450...575, approximately 4.4...5.6 V coil supply if
the ADC reference is exactly 5 V. Expected nominal reading is about 512. This
is an uncalibrated power-presence guard using the Nano supply as its reference,
not a precision voltage measurement or an independent monitor. It does not
measure coil current or contact state, and faults entirely between samples can
escape detection. `P` reads the raw ADC even when routing is unavailable.

V2 SMA shields are separate nets with individual ground testpoints; v1 shields
share circuit ground. The relay matrix switches the center conductors only.
Do not infer switched shields or automatic shield grounding from a route.

## The 64 coil-drive bits and SPI ordering

The serial chain is
`MOSI -> ICi1 -> ICi2 -> ICi3 -> ICi4 -> ICi5 -> ICi6 -> ICi7 -> ICi8 -> MISO`.
Measurement row `r=0...3` uses ICi(2*r+1) for its first byte and ICi(2*r+2) for
its second byte. Firmware `coils[0]` belongs to ICi1 and `coils[7]` to ICi8.

Use SPI mode 0 at 1 MHz, most-significant bit first. Transmit bytes in order
`coils[7], coils[6], ..., coils[0]` so the first byte reaches the farthest chip.
Each byte's bit `b` drives that chip's DRAIN`b`. A stored one enables a low-side
current sink when `/G` is low. SRCK shifts on a rising edge; RCK latches on a
rising edge. Keep RCK low during shifting.

The following offsets are **coil bits within one row's 16-bit block**, not
logical connection bits:

| Device | SET offset | RESET offset | Chip within row | SET / RESET drain |
|---|---:|---:|---|---|
| 1 | 0 | 1 | First | 0 / 1 |
| 2 | 2 | 3 | First | 2 / 3 |
| 3 | 4 | 5 | First | 4 / 5 |
| 4 | 6 | 7 | First | 6 / 7 |
| 5 | 15 | 14 | Second | 7 / 6 |
| 6 | 13 | 12 | Second | 5 / 4 |
| 7 | 8 | 9 | Second | 0 / 1 |
| 8 | 10 | 11 | Second | 2 / 3 |

For offset `b`, absolute coil bit is `16*r+b`, byte index is `2*r+b/8` with
integer division, and the byte mask is `1U << (b%8)`. In particular, contacts
5 and 6 are not sequential even/odd pairs. Examples of complete eight-byte
SPI transfers, listed in transmission order:

| Action | Bytes sent, ICi8 first |
|---|---|
| SET M1-device1 | `00 00 00 00 00 00 00 01` |
| RESET M1-device1 | `00 00 00 00 00 00 00 02` |
| SET M1-device5 | `00 00 00 00 00 00 80 00` |
| SET M4-device8 | `04 00 00 00 00 00 00 00` |

Before each pulse, the firmware keeps `/G` high and shifts the entire intended
mask twice. The second transfer must return the first transfer's bytes through
MISO. Only then does it pulse RCK and enable outputs. This verifies digital
shift-chain communication; it cannot verify coil current, storage-latch
operation or mechanical contact position independently.

## Pulse timing, startup and failure behavior

Panasonic recommends SET and RESET pulses of at least 10 ms at rated coil
voltage. The implemented pulse is 10 ms, followed by disabling outputs,
clearing the shift/storage registers and waiting another 2 ms. For a connected
row changing destination, the complete new SET pulse and 2 ms margin precede
the old RESET pulse. Float-to-pin needs only SET, pin-to-float only RESET, and
unchanged destinations need neither. Each M1...M4 update is a separate command;
make-before-break applies within each row change. Setting the vector channel
`M` uses one firmware `A` command, making all four new connections before
opening any old connection. This grouped update reduces USB transactions.

The extra 2 ms is an engineering margin, not a measured bounce guarantee.
The manufacturer's initial switching-time specification is 4 ms maximum at
rated voltage and 20 degrees C, excluding bounce. There is no physical contact
feedback to determine the exact instant of closure.

The 5 V coils draw 28.1 mA nominal each. Firmware limits each pulse to four
coils, about 112 mA total. Pulsing all 32 at once would demand about 0.9 A,
above the input PPTC's hold rating. Boot disables `/G` and clears only the
coil-drive registers. It sends no SET or RESET pulses and leaves all latching
contacts untouched, with their commanded positions marked unknown.

Opening the Nano serial port may reset the controller. Protocol 2 preserves
the contacts across that reset; the driver allows two seconds for boot.
Opening, closing, flushing, communication retries and power/SPI failures never
request a float reset. Power or shift-chain failure invalidates stored routing
and reports an error, without attempting a rollback or automatic disconnection.
Once power is valid, the user's next explicit M1...M4 or M set establishes only
the requested rows. Unknown rows need a SET pulse for each requested nonzero
contact, followed by batched RESET pulses for all other contacts in those rows;
known rows retain the faster single-old-contact switching path. All additions
complete before any removals, with no more than four coils per pulse.

Literal zero explicitly requests floating the addressed row. The separate
`resetToFloat()` method / `F` command explicitly resets all 32 relays in eight
batches; it is never used automatically. Maintaining connections to lock-ins
can be safer than floating a gated sample, so float is not a cleanup policy.
The firmware and driver have no local retry loop; rack-backed calls follow
the rack's configured retry policy. A failed partial update can leave contacts
at an intermediate arrangement, which must be reported as unknown.

## Current USB protocol and programming

Runtime communication is 500000 baud, 8N1, LF-terminated ASCII. There are no
spaces or CR characters. This baud rate is exact for the Nano's 16 MHz UART.
Send one request and consume its response before sending the next. There is no
unsolicited boot message; replies to successful changes follow the completed
coil pulses and settling intervals.

| Request, excluding LF | Response, excluding LF |
|---|---|
| `I` | `EBB4X8 2` |
| `P` | `P` followed by raw A0 ADC counts |
| `G` | `Sdddd`: each row is a canonical destination 0...8 or `?` for unknown |
| `Mrc` | Set row r=1...4 to destination c=0...8; reply `Sdddd` |
| `Adddd` | Set all four canonical destinations; reply `Sdddd` |
| `F` | Reset all 32 relays; reply `S0000` on success |

Host code wraps nonzero inputs over contacts 1...`nPins` and preserves literal zero
as float. `nPins` is local to MATLAB; firmware accepts canonical digits 0...8.
Error responses are `E1`
syntax/unknown command, `E2` line longer than
five characters, `E3` invalid row/destination, `E4` coil supply outside its
allowed range before a command, `E5` shift echo mismatch or power failure
during switching. Unknown rows are represented by `?`, not a claimed zero.
`I` and `P` remain available during power faults.

The firmware uses fixed command/state/coil arrays and bounded stack locals;
there is no Arduino `String`, dynamic allocation or EEPROM writing. The
current command body buffer is five bytes and is length-based, without a NUL
terminator. While an overlong frame is active, its remaining input is discarded
through LF without executing a suffix. After 100 ms without a byte, an abandoned
partial or overlong frame expires and framing resets; subsequent bytes begin a
new command. State is stored only in SRAM and marked unknown on boot; explicit
sets establish it without automatic floating. The protocol-2 Nano build uses
3916 bytes flash and 235 bytes static RAM; build output is the authority after
future changes.

The driver requires protocol 2 and does not accept older firmware. Protocol 2
was uploaded to the COM3 prototype on 2026-11-06 after the user confirmed the
sample was disconnected. The older protocol-1 sketch automatically floats on
reset; merely opening a unit still running it can trigger that behavior before
the identity check. Upgrading another protocol-1 unit requires a safe hardware
transition. Updating source files alone does not update a board.

From the repository root:

```powershell
arduino-cli compile --fqbn arduino:avr:nano:cpu=atmega328 code/instruments/@instrument_breakoutBox4x8/arduino/breakout_box_4x8
arduino-cli upload --fqbn arduino:avr:nano:cpu=atmega328 -p COM3 code/instruments/@instrument_breakoutBox4x8/arduino/breakout_box_4x8
```

The installed Arduino IDE bundles `arduino-cli.exe` under
`resources/app/lib/backend/resources/`. COM3 and the modern ATmega328P
bootloader were identified for this unit; another unit must be identified
before programming. Keep build products, firmware backups, logs and scan
outputs under repository `temp/breakout_box/`, which is git-ignored.

The tested FTDI VCP receive-latency timer was 16 ms; a state-query round trip
took about 16 ms. The historical combined four-row `A` update and ACK took
about 32 ms. The current four-channel scan uses four separate `M` transactions,
so that combined-update timing does not describe its per-point performance.
The remaining host optimization is setting the VCP Latency Timer
to 2 ms in Device Manager, as described by [FTDI](https://ftdichip.com/Support/Knowledgebase/an232b_04adjlatency.htm).
Registry modification was denied during validation, so it was left unchanged.
Runtime D2XX configuration did not survive reopening the VCP, and padding
replies did not improve measured latency; neither is used by this driver.

## Protocol-2 verification on 2026-11-06

The Nano sketch compiled successfully. A native harness executing the
actual sketch verified startup/reboot with no coil pulses, preservation of
pre-existing contacts, per-row unknown state, explicit recovery without float,
324 known-row transitions, four-coil limits, SET-before-RESET ordering, 10 ms
pulses plus at least 2 ms margin, framing and power/SPI fault handling. It
also checked zero dynamic allocations in command execution. Local build and
test evidence is under `temp/breakout_box/no_auto_float/` in sm-dev.
All 21 MATLAB driver/acknowledgment tests passed, including startup without
relay commands and an unknown-state setcheck error after two rack check attempts.
The saved scan's format tests and full 3208-point simulated safe/turbo scans
passed with no finish actions, retaining the final connections `[8 5 1 4]`.

After the user's sample-disconnected confirmation and a 20-second heads-up,
protocol 2 was uploaded to COM3. Live tests confirmed identity `EBB4X8 2`,
power reading `P509`, unknown routing on boot/reopen, individual row recovery,
and all eight nonzero routing positions. The real MATLAB driver/rack passed
unknown-state setup, scalar/group writes and setcheck. The final commanded
state was `[1 6 2 5]`; no test requested zero or `F` after upload. Physical
contact continuity was not measured. Logs and returned states are in the same
validation directory.

## Historical validation on 2026-11-05

These historical tests used protocol 1, including its former automatic boot
and finish resets; they are not evidence that protocol 2 is installed.
Host execution of the actual sketch covered all 324 single-row transitions,
simultaneous four-row make-before-break, independent PCB coil masks, startup
reset, four-coil limits, pulse timing, malformed and oversized frames, 1000
hostile long lines, and power/SPI fault invalidation. MATLAB mock tests covered
modulo arithmetic, exact setcheck, invalid inputs and acknowledgment handling.

On the installed controller, all 36 row/destination selections, eight rotated
routes, invalid-command checks and 500 state queries passed. Real MATLAB safe
and turbo eight-position scans verified their routes and final commanded
`[0 0 0 0]`; durations were 1.053 s and 0.629 s. A later 401-point turbo scan
verified all 1604 destination values in 30.804 s, averaging 76.819 ms per point
with setcheck and routing readback enabled, and finished at commanded float.
Those scans used the earlier `[1 5 2 4]` starting geometry and combined
four-row command path. The current
eight-point circuit scan sets M1...M4 in four transactions per point; its performance
must be measured separately. These historical measurements describe
routing-state scans, not sample transport or electrical continuity tests.

The initial `P269`/`E4` fault is retained in the project validation history.
After the user confirmed 12 V input, a later reading was `P509` and all live
tests passed without relaxing the power guard. The initial fault's physical
cause was not established.

## Future unrestricted 32-crosspoint driver: proposed representation

**This section is a design specification for future work. The current
`EBB4X8 2` firmware does not implement arbitrary masks or the commands below.**
The present M1...M4 channels select one destination per row, not a bitmask.

Use a logical unsigned 32-bit connection mask with one bit per relay:

```text
logical bit k = 8*(measurementPin-1) + (devicePin-1)
bit 1 = crosspoint closed; bit 0 = crosspoint open
bits  0...7  = M1-device1...8
bits  8...15 = M2-device1...8
bits 16...23 = M3-device1...8
bits 24...31 = M4-device1...8
```

This is distinct from the 64 SET/RESET coil-drive bits above. A logical one
describes the retained contact state; a coil-drive one requests a temporary
pulse. In particular, logical mask `FFFFFFFF` means all contacts closed;
eight coil bytes of `FF` would energize both coils of every relay and must
never be used.

| Logical mask, hexadecimal | Meaning | Row masks `[M1 M2 M3 M4]`, hexadecimal |
|---|---|---|
| `00000000` | All crosspoints open | `00 00 00 00` |
| `00000001` | M1-device1 | `01 00 00 00` |
| `00000081` | M1-devices 1 and 8 simultaneously | `81 00 00 00` |
| `00000481` | Previous example plus M2-device3 | `81 04 00 00` |
| `10022001` | User-defined starting geometry `[S D A B]=[1 6 2 5]` | `01 20 02 10` |
| `80000000` | M4-device8, logical bit 31 | `00 00 00 80` |
| `FFFFFFFF` | All 32 crosspoints closed | `FF FF FF FF` |

The last configuration electrically joins all measurement and device center
conductors. Fully independent crosspoint control does not imply electrical
isolation between connections that share a row or column.

All unsigned 32-bit integers, including `4294967295`, are exactly representable
as MATLAB doubles. A scalar sm channel can therefore carry the full mask as a
double, with explicit finite/integer/range checks before conversion to
`uint32`. Do not pass through `int32`, which cannot represent bit 31 as a
positive value, and do not rely on an integer cast to validate its input.

```matlab
mask = uint32(2147483648);       % 0x80000000: M4-device8
mask = bitor(mask, uint32(129)); % 0x80000081: also M1-devices 1 and 8
maskAsDouble = double(mask);    % exact for every uint32 mask
rowMasks = zeros(1, 4, "uint8");
for row = 1:4
    rowMasks(row) = uint8(bitand(bitshift(mask, -8*(row-1)), uint32(255)));
end
% rowMasks = uint8([129 0 0 128]); reconstruct as:
maskAgain = uint32(0);
for row = 1:4
    maskAgain = bitor(maskAgain, bitshift(uint32(rowMasks(row)), 8*(row-1)));
end
```

On the AVR, `int` is only 16 bits: use `uint32_t(1) << k` for logical bit
construction, not `1 << k`. Keeping state as four preallocated row bytes also
avoids 64-bit arithmetic: translate each changed logical bit through the
SET/RESET lookup table into the existing eight-byte coil buffer.

### Proposed wire contract and readback

A versioned extension could identify itself as `EBB4X8 3` and add:

| Proposed request | Proposed response |
|---|---|
| `W` plus exactly eight hexadecimal digits | Set full logical mask; reply `B` plus the accepted eight-digit mask |
| `R` | Read full stored mask as `B` plus eight hexadecimal digits |

For example, `W00000081\n` would request M1-devices 1 and 8 and acknowledge
`B00000081\n`. The eight digits represent the conventional most-significant
hexadecimal digit first unsigned 32-bit number. Thus the string `10022001`
encodes row bytes `[01 20 02 10]` in M1...M4 order; the string's byte groups
appear in M4...M1 order. State can be stored and exposed as four row bytes, but
their ordering must be explicit in both firmware and host conversion code.
This proposed text encoding is separate from the eight-byte SPI coil order.

Use a new `mask` channel and a four-element `rowMasks` readback, or another
explicitly named API. A single destination digit cannot represent a row with
several closed crosspoints; any retained `M1`...`M4` API needs explicit semantics
for that case, and `M` must not silently change its destination-vector meaning.
Setcheck must compare all 32 stored bits, and every SET must consume its ACK
even when separate setcheck is disabled.

The proposed write body is nine characters, versus the current five-byte
command buffer. Increase the fixed buffer to nine bytes for length-based
parsing, or ten if adding a NUL terminator. A fixed ten-byte response can hold
`B` + eight digits + LF; add a byte if a NUL-terminated formatting routine is
used. Validate the entire command length, opcode and all eight hex digits
before modifying coils or state. Reject overflow and malformed digits; do not
truncate, wrap, partially apply, or parse a valid suffix of an invalid frame.
Keep the request/reply discipline, bounded timeout handling and no unsolicited
messages. Version the identity so the current driver fails clearly against
an incompatible wire contract.

### Proposed unrestricted switching algorithm

With known current mask `old` and validated requested mask `next`:

1. Compute additions `next & ~old` and removals `old & ~next` within 32 bits.
2. Process every addition before processing any removal. Split additions into
   batches of at most four relays, translate to SET coil bits, verify the full
   SPI echo, pulse for 10 ms, disable and clear outputs, then wait 2 ms.
3. After all addition batches have completed, process removal batches of at
   most four with RESET coil bits and the same timing. No coil is held on to
   maintain a connection. A no-change request needs no pulse.
4. Commit the new stored mask and acknowledge only after all batches succeed.
   If power or digital verification fails at any stage, disable outputs and
   mark state unknown. Never return the requested mask as successful merely
   because some additions succeeded.
5. Preserve contacts at startup and after faults. For an explicit requested
   mask while state is unknown, SET every requested connection before RESETting
   the unrequested connections, still batched at four coils. Establish mask
   zero only when the user explicitly requests it. Do not attempt a guessed
   rollback or an automatic all-float reset.

Preallocate four current row bytes, four requested row bytes, eight coil bytes
and the bounded input/output buffers. Iterate the fixed 32 crosspoints instead
of allocating a variable-length list of changed relays. Keep SET and RESET
masks separate and enforce the four-coil bound when filling each batch. The
existing startup, supply guard and lack of physical contact feedback still
apply to the unrestricted design.

Before using such an extension, test all 32 individual crosspoints against the
PCB mapping, multiple bits in one row, logical bit 31, all-zero/all-one masks,
changes needing several batches, additions-before-removals across batch
boundaries, partial failures, overflow parsing, exact host readback and reset
recovery. Physical continuity testing remains a separate check of the built
board rather than something a stored mask can establish.

## Manufacturer references

- [Panasonic TX-TH datasheet](https://industry.panasonic.com/ac/cdn/e/control/relay/signal/catalog/mech_eng_txth.pdf): PDF pages 5-6 give 5 V coil ratings and switching times; page 8 gives SA/LT polarity and contact diagram; page 11 recommends at least 10 ms SET/RESET pulses and initialization after power-on.
- [TI TPIC6B595 datasheet](https://www.ti.com/lit/ds/symlink/tpic6b595.pdf): shift/latch edges, active-low output enable, serial chaining and low-side sink behavior.
