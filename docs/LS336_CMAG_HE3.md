# Lake Shore 336 and the C-Mag He-3 insert

The standard setup reads inputs A–D and sets outputs 1–4 respectively. Keep `LS336_CMagHe3 = false` for that wiring. Use the C-Mag profile only on an insert where the sample and sorption pump share Output 1.

## Update a setup script

In your copy of [demo.m](../demos/demo.m), set the controller address and choose the profile. For the shared output insert, the three flags should read as follows.

```matlab
LS336_Use = 1;
LS336_CMagHe3 = true;
virtual_LS336He3_Use = LS336_CMagHe3;
```

The third line follows the profile automatically. With the controller disabled, neither instrument is created. Running setup alone never starts a cycle.

When updating an older setup, copy the physical `if LS336_Use` block, the virtual `if LS336_Use && virtual_LS336He3_Use` block, and the `if LS336_Use && LS336_CMagHe3` dialog after `smready(recipe)` from the demo. Older copies without the dialog can use the commands below.

## Read and set temperatures

The demo reads all four thermometers in kelvin. The output numbers below are the addresses SM uses for setpoints. The 336 has two powered heater outputs. Outputs 3 and 4 are analog control signals.

| Rack channel | Sensor | Standard output | C-Mag output |
| --- | --- | --- | --- |
| `T` | A, sample | 1 | 1, Zone |
| `T_VTI` | B, VTI tail | 2 | 2 |
| `T_CON` | C, 1 K condenser | 3 | Read-only |
| `T_SORP` | D, sorption pump | 4 | 1, closed-loop PID |

Use `smget("T_CON")` or record the channel in a scan. The He-3 driver rejects all `T_CON` setpoints, including zero, without writing to Output 3.

## Confirm the Output 1 wiring

The C-Mag He-3 demo asks **once at startup** which heater is physically connected to Output 1. Check the cable and select **Sample** or **Pump**. Closing the dialog or choosing **Unconfirmed** blocks positive Output 1 setpoints. Temperature reads and Output 1 cooldown remain available. The dialog never appears during a scan.

Select the matching mode and feedback input in kelvin on the controller. SM checks these settings and leaves them unchanged. After rewiring, check the cable again and update the choice in MATLAB while the rack is idle, before requesting heat.

| Heater actually connected | Controller setting | Command |
| --- | --- | --- |
| Sample | Zone on A | `smset("LS336", "confirmedHeater", "sample")` |
| Main sorption pump | Closed-loop PID on D | `smset("LS336", "confirmedHeater", "pump")` |

Avoid hard-coding a heater choice in the setup script. SM remembers the operator's choice for the controller session and cannot detect a cable change. Check it with `smget("LS336", "confirmedHeater")` or clear it with `smset("LS336", "confirmedHeater", "")`. Clearing it does not turn off a running heater.

## Set temperatures

Positive setpoints on Output 1 require the operator's choice and controller feedback to agree with the requested channel. You can read A and D together, but cannot set both together.

- **Sample (A).** Heating requires Zone mode. The zone table must cover the setpoint path, use A or Default along it, and provide an active range at a positive target. SM still accepts a zero request if the sample was left in PID mode.
- **Sorption pump (D).** SM requires closed-loop PID. Positive targets use Medium through 30 K and High above 30 K. A zero request first switches the heater range Off and verifies it, then requests a 0 K setpoint.
- **Settling.** With `requireSetCheck` enabled, a positive Output 1 set waits for the controller ramp to finish and for readings within ±0.05 K for 60 seconds (`outputOneStabilitySeconds`). The VTI keeps its ±0.1 K check.
- **Whole-system commands.** The He-3 profile rejects `warmup()` before sending any command to either output. The standard profile retains its 300 K warmup. `cooldown()` requests zero on both outputs and handles D by switching its heater range Off first.

## Heater power and temperature limits

The sample and main sorption pump heaters are each rated **25 Ω, 15 W maximum** (Cryomagnetics C-Mag He-3 insert manual, p. 4). This rating applies to the two interchangeable loads on Output 1. Verify the VTI tail heater on Output 2 separately.

Before a positive set on A or D, SM reads `HTRSET? 1`. It requires the 25 Ω setting and either the 0.707 A preset (about 12.5 W at 25 Ω) or a user limit of 0.100 to 0.774 A. SM rejects incompatible settings and leaves the controller configuration unchanged. A power limit alone cannot prevent the wrong heater from getting hot.

The controller can monitor a separate temperature limit on each sensor. For example, if D controls Output 1 while the cable goes to the sample, A can detect the sample warming even while D stays cold. Exceeding an enabled limit shuts off **all control outputs**, including the VTI heater. A limit of zero disables that input's cutoff.

Read `TLIMIT? A` and `TLIMIT? D` to check the actual limits. SM checks the selected input's limit during positive sets and leaves both settings unchanged. Use limits approved for the insert and the intended operating stage. The 40 K pump target is an operating setpoint. It does not establish a safe cutoff.

The [Model 336 manual](https://www.lakeshore.com/docs/default-source/product-downloads/336manual.pdf) covers these limits in §§4.4.12 and 4.5.1.1, USB virtual serial in §6.3, and the `HTRSET` and `TLIMIT` commands in §6.6. The SM demo uses GPIB.

## Run a recondensation cycle

**Verify the wiring locally first.** Confirm the cable from Output 1 goes to the main sorption pump. Both heaters have the same nominal resistance, so controller settings cannot identify which one is connected.

1. Check that `T_SORP` maps to `T_D`. Its rack limits must allow both 0 and 40 K. Leave software ramping disabled for this channel so the rack can request zero immediately.
2. With the rack idle, confirm the pump connection as described above and verify PID on D. SM refuses to start if MATLAB pauses are disabled on the worker. Start the cycle explicitly from MATLAB.

   ```matlab
   smeval("handle_LS336He3.recondenseHe3()")
   ```

3. SM requests 40 K. Once the ramp ends, the pump must stay within 40 ± 0.2 K for 30 seconds. An out-of-band reading resets the 30-second timer. The default warmup timeout (`setTimeout`) is two hours.
4. Once the pump stabilizes, SM starts a **60-minute timed hold** and leaves regulation to the LS336's PID loop. SM reports elapsed time every 10 minutes without querying the controller. **SM cannot detect temperature drift or a controller fault during the hold.**

The call occupies the worker. At the end of the cycle or on a handled error during heating, SM attempts to turn the range Off and request zero while D remains selected. Interrupting the client may leave the worker running. **Verify the heater state at the controller after any interruption, communication failure or feedback change.**

For controller settings, see the [Model 336 manual](https://www.lakeshore.com/docs/default-source/product-downloads/336manual.pdf), sections 4.5, 5.3 and 6.6. For the checks SM performs, see the [controller driver](../code/instruments/instrument_LS336.m) and [cycle implementation](../code/instruments/virtualInstrument_LS336He3.m).
