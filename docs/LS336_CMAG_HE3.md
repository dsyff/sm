# Lake Shore 336 and the C-Mag He-3 insert

The standard setup reads inputs A–D and sets outputs 1–4 respectively. Keep `LS336_CMagHe3 = false` for that wiring. Use the C-Mag profile only on an insert where the sample and sorption pump share Output 1.

## Update a setup script

In your copy of [demo.m](../demos/demo.m), set the controller address and choose the profile. For the shared output insert, the three flags should read as follows.

```matlab
LS336_Use = 1;
LS336_CMagHe3 = true;
virtual_LS336He3_Use = LS336_CMagHe3;
```

The third line follows the profile automatically. If you are updating an older script, also copy the `if LS336_Use` block, including `cMagHe3 = LS336_CMagHe3`, and the `if LS336_Use && virtual_LS336He3_Use` block from the demo. With the controller disabled, neither instrument is created. Running setup alone never starts a cycle.

## Read and set temperatures

The demo uses these names and reads temperatures in kelvin. Only the output mapping changes with the profile.

| Rack channel | Sensor | Standard output | C-Mag output |
| --- | --- | --- | --- |
| `T` | A, sample | 1 | 1 |
| `T_VTI` | B | 2 | 2 |
| `T_CON` | C | 3 | 3 |
| `T_SORP` | D, sorption pump | 4 | 1 |

For the C-Mag profile, **select the feedback input on the controller** before setting Output 1 and use kelvin for the selected input. SM checks the assignment and leaves it unchanged. You can read A and D together. You cannot set `T` and `T_SORP` together.

- **Sample (A).** In PID mode, a positive setpoint keeps the active range or selects Low if the range is Off. In Zone mode, the controller table must cover the path, use A or Default along it, and provide an active range at a positive target.
- **Sorption pump (D).** SM requires PID. Positive targets use Medium through 30 K and High above 30 K. A zero request first switches the heater range Off and verifies it, then requests a 0 K setpoint.
- **Settling.** With `requireSetCheck` enabled, a positive Output 1 set waits for the controller ramp to finish and for readings within ±0.05 K for 60 seconds (`outputOneStabilitySeconds`). B and C keep their ±0.1 K check.
- **Whole-system commands.** `warmup()` requests 300 K on outputs 1 and 2 and requires A on Output 1 in this profile. `cooldown()` requests zero on both outputs and handles D by switching its heater range Off first.

## Run a monitored recondensation cycle

**Verify the insert wiring and pump rating locally first.** The driver assumes 15 W at 25 Ω for this insert. For positive pump targets it checks the controller's configured resistance and current limit (25 Ω and the 0.707 A preset or a user limit from 0.100 to 0.774 A). Those settings cannot establish the physical heater rating.

1. Check that `T_SORP` maps to `T_D`. Its rack limits must allow both 0 and 40 K. Leave software ramping disabled for this channel so the rack can request zero immediately.
2. Confirm Output 1 uses PID with D selected and the rack is idle. Start the cycle explicitly from MATLAB.

   ```matlab
   smeval("handle_LS336He3.recondenseHe3()")
   ```

3. SM requests 40 K and waits for 30 seconds within ±0.2 K after ramping ends. The default stabilization timeout (`setTimeout`) is two hours. The **60-minute hold** starts only after stabilization.
4. During the hold, SM checks the pump at intervals of up to 10 seconds and reports progress every 10 minutes. Leaving the band, starting a ramp or failing a controller check aborts the hold.

The call occupies the worker. At the end of the cycle or on a handled error during heating, SM attempts to turn the range Off and request zero while D remains selected. Interrupting the client may leave the worker running. **Verify the heater state at the controller after any interruption, communication failure or feedback change.**

For controller settings, see the [Model 336 manual](https://www.lakeshore.com/docs/default-source/product-downloads/336manual.pdf), sections 4.5, 5.3 and 6.6. For the checks SM performs, see the [controller driver](../code/instruments/instrument_LS336.m) and [cycle implementation](../code/instruments/virtualInstrument_LS336He3.m).
