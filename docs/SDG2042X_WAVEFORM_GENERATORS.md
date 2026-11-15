# SDG2042X synchronized outputs and TrueARB

**Complex functionality belongs in virtual instruments.** Physical classes own device get/set commands; virtual instruments own protection, synchronization and scan mappings. These changes use the existing rack APIs without changing the engine or TARB driver.

## Changes and migration (2026-11-14)

- Mixed DDS supports 72 tones, individual `on_N` controls, and a complete `waveform` vector. Client-side `smloadSDG2042XCSV` reads the CSV and sends one vector through `smset`.
- Pure already had two physical outputs. Both now use **native SINE**, with independent frequencies, amplitudes and phases, instead of uploaded sine arrays. Its constructor now takes only the address and `internalTimebase`; remove `waveformArraySize` and `uploadFundamentalFrequencyHz` from pure setup. Mixed DDS keeps those options.
- Pure amplitudes are direct HiZ Vpp, with no ARB multiplier. **Zero amplitude turns that output OFF.** Nonzero amplitudes must be at least 2 mVpp. Initial pure settings are zero amplitude, 1 Hz and zero phase on both outputs.
- One `virtualInstrument_SDG2042X_mixed` coordinates both raw generators: ground both pots, apply/check all pending mixed and pure changes, resync the mixed master once, wait, then restore both pots. Ordinary `mix_*` and `pure_*` channels use this virtual instrument. Raw instruments are named `SDG2042X_mixed_raw` and `SDG2042X_pure_raw` in the recipe.
- `smset("mix_resync", 1)` requests the same protected sequence without changing tones. Resync is also automatic after any changed mixed or pure target, including a pure frequency change. An identical repeated setting does not reprogram or resync; use the explicit channel when needed.
- `n_tones` sweeps the enabled prefix of tones 3–72, leaving tones 1 and 2 untouched. For arbitrary setpoint lists on any scalar channel, use [`virtualInstrument_array`](ARBITRARY_ARRAY_SWEEPS.md).
- Servo transport failures invalidate the serial connection so the existing rack retry can reopen and retry; there is no extra driver retry loop.

[`demos/demo.m`](../demos/demo.m) shows the recipe setup. The adapted local main script is `personal setup scripts/test20206_11_02.m` in the Desktop repository, with its original instrument flags and addresses retained. It keeps the CSV filename `drive_waveform_seva's_diagram_2x2_250mVpp.csv`; that file must be available at the configured path, or set `mixedCSVFile = ""` to skip initial loading.

## Physical drivers

This guide describes the three SDG2042X instrument classes currently provided by `sm-dev`:

| Class | Generator mode | Waveform organization |
| --- | --- | --- |
| [`instrument_SDG2042X_mixed`](../code/instruments/instrument_SDG2042X_mixed.m) | DDS/ARB frequency mode | Up to 72 individually enabled tones summed into one waveform and used by both physical outputs |
| [`instrument_SDG2042X_pure`](../code/instruments/instrument_SDG2042X_pure.m) | Native SINE | Two independent pure lock-in reference tones, one per physical output |
| [`instrument_SDG2042X_mixed_TARB`](../code/instruments/instrument_SDG2042X_mixed_TARB.m) | TrueARB sample-rate mode | Up to 25 tones summed into one waveform and used by both physical outputs |

The mixed DDS and mixed TARB classes are alternative ways to drive a mixed waveform. The pure instrument is intended to feed lock-in amplifier reference inputs: tone 1 is output on C1 and tone 2 on C2. The canonical recipe setup is in [`demos/demo.m`](../demos/demo.m).

## Constructor settings

The mixed DDS and mixed TARB constructors accept:

```matlab
instrument_ClassName(address, ...
    waveformArraySize = 2e5, ...
    uploadFundamentalFrequencyHz = 1, ...
    internalTimebase = true)
```

| Setting | Meaning |
| --- | --- |
| `address` | VISA resource string passed to `visadev`. The VISA terminator is configured as LF. |
| `waveformArraySize` | Positive integer number of uploaded `int16` waveform samples. |
| `uploadFundamentalFrequencyHz` | Positive fundamental frequency `f0`. One uploaded waveform spans `1/f0` seconds. |
| `internalTimebase` | Selects the internal (`true`) or external (`false`) reference oscillator. In the DDS classes it also selects CASCADE master or slave mode. |

The native pure constructor is:

```matlab
instrument_SDG2042X_pure(address, internalTimebase = false)
```

Use external timebase (`false`) for the pure slave paired with the mixed master. The pure class defaults to internal timebase (`true`) for standalone use. There is no pure waveform length or upload fundamental.

The mixed-class defaults are shown above. The demo uses `2^15` samples for mixed DDS and `2^20` samples for TARB. These values are waveform point counts, not DAC bit depths. They are the largest sizes verified on the project hardware: oscilloscope tests showed malformed output when larger arrays were used. Treat `2^15` for DDS and `2^20` for TARB as safe upper limits for the tested SDG2042X hardware/firmware, and do not increase `waveformArraySize` unless the resulting output is verified on an oscilloscope under the intended operating conditions. These empirical limits are stricter than the [SDG2000X datasheet](https://siglentna.com/wp-content/uploads/dlm_uploads/2025/11/SDG2000X_DataSheet_EN02H.pdf), which specifies 16-bit vertical resolution and a general arbitrary-waveform length of 8 to 8M points.

For TARB, the configured sample rate is

```text
sample rate = waveformArraySize * uploadFundamentalFrequencyHz
```

and must be less than `1.2e9` samples/s. Both mixed upload paths reject a final binary command larger than 16 MiB.

Constructing any of these classes sends `*RST` and reconfigures the connected generator. Mixed classes upload a zero waveform and enable their outputs. Native pure configures two 1 Hz sine outputs with zero requested amplitude and leaves both outputs OFF.

## Waveform and frequency convention

For tone `k`, the requested signal is constructed as

```text
x_k(t) = amplitude_k / 2 * sin(2*pi*frequency_k*t
                               + (phase_k + global_phase_offset)*pi/180)
```

`amplitude_k` is in Vpp, `frequency_k` is in Hz, and both phase values are in degrees. Mixed DDS sums the enabled tones among its 72 slots; mixed TARB sums all 25 cached tones. Native pure sets the sine parameters directly for tone 1 on C1 and tone 2 on C2. Its frequency is the hardware `BSWV FRQ` value, without a repetition-grid constraint.

For mixed waveforms, the sample times cover one fundamental period:

```text
fs = waveformArraySize * uploadFundamentalFrequencyHz
t  = (0:waveformArraySize-1) / fs
```

For a seamless, spectrally pure repeating waveform, choose tone frequencies that are integer multiples of `uploadFundamentalFrequencyHz`.

Before upload, each waveform has its residual numerical mean removed. It is then normalized to the signed 16-bit DAC range, while the generator amplitude is set so that the physical output retains the requested voltage scale. The mixed DDS implementation applies its internal amplitude multiplier when sending the final `BSWV AMP` command; rack-facing amplitudes remain Vpp and should not be pre-scaled.

## Channels

The mixed DDS instrument registers these channels for tones 1 through 72 (TARB retains tones 1 through 25):

- `amplitude_N` in Vpp
- `phase_N` in degrees
- `frequency_N` in Hz
- `global_phase_offset` in degrees

DDS also registers `on_N` (exactly 0 or 1), `enabled` (all 72 on/off values), and `waveform` (289 values: `[A1; phase1; f1; on1; ...; A72; phase72; f72; on72; globalPhase]`). Disabling a tone preserves its amplitude, phase and frequency. Initial amplitudes are zero and initial on values are one, so existing amplitude-only controls continue to work. A vector waveform write replaces the complete target in one operation.

Native pure registers `amplitude_1/2`, `phase_1/2`, `frequency_1/2`, `global_phase_offset`, and `settings` (7 values: `[A1; phase1; f1; A2; phase2; f2; globalPhase]`). Phase commands wrap `phase_N + global_phase_offset` modulo 360 degrees. Frequencies must be 1 microhertz–40 MHz. HiZ amplitude is zero (OFF) or 2 mVpp–20 Vpp through 20 MHz, with a 10 Vpp maximum above 20 MHz. These ranges follow the [Siglent product catalog](https://int.siglent.com/u_file/document/Siglent%20time-domain%20products%20catalog%20202302.pdf) and the [SDG2042X specification](https://siglentna.com/product/sdg2042x/).

Mixed DDS also has `resync`: set 1 to request master synchronization, read 1 when no request is pending. This is a command-completion flag, not a measured phase-lock status. The virtual controller uses this raw channel after both generators finish.

Each class keeps two separate caches: the requested target settings and the settings last applied successfully to the generator. Channel reads return the latter; they do not query or decode generator waveform memory.

`setWrite` only changes the target cache. The first subsequent `setCheck` reconciles all pending changes:

- In a mixed class, one complete mixed waveform is rebuilt and uploaded, regardless of how many tone fields changed.
- In the pure class, each changed output receives one native SINE configuration. Changing `global_phase_offset` configures both outputs.
- Mixed outputs must report `ON`; pure outputs must report `ON` for positive amplitude and `OFF` for zero amplitude. Only then does the raw applied-settings cache advance. Later checks in the same batch compare caches and perform no I/O. The virtual applied cache advances only after the entire protected sequence succeeds.

Keep `requireSetCheck = true` for these classes. If it is `false`, the framework intentionally skips `setCheck`; `setWrite` then records pending targets but does not apply them to the generator.

## DDS and TARB configuration

Both mixed modes configure C1 and C2 as ARB outputs, use high-impedance load mode, and set the hardware offset and phase to zero because offset and phase are encoded in the uploaded samples.

### DDS mode

The mixed DDS class configures:

```text
C1/C2:SRATE MODE,DDS
C1/C2:BSWV FRQ,<uploadFundamentalFrequencyHz>
```

The waveform is still transferred as binary ARB data. The `BSWV FRQ` setting controls the repetition rate of the uploaded period. The source comments note that some SDG firmware may not accept the explicit `SRATE MODE,DDS` command.

### Native pure mode

For each changed output, native pure disables that output, sends
`C#:BSWV WVTP,SINE,FRQ,<Hz>,AMP,<Vpp>,OFST,0,PHSE,<degrees>`, then enables it only for positive requested amplitude. It sends no waveform samples or `SRATE` commands. When requested amplitude is zero, the hardware amplitude parameter is held at its 2 mVpp minimum while the output remains OFF. See the [Siglent programming guide](https://siglentna.com/wp-content/uploads/dlm_uploads/2023/01/SDG_Programming-Guide_PG02-E05A-12.pdf) for `BSWV` syntax.

### TrueARB mode

The mixed TARB class configures:

```text
C1/C2:SRATE MODE,TARB
C1/C2:SRATE VALUE,<waveformArraySize * uploadFundamentalFrequencyHz>
```

In this mode the explicit sample rate controls playback. Hardware testing for this setup found that TARB could not be used for master/slave CASCADE synchronization, so the TARB class deliberately does not configure CASCADE; use the DDS classes when multiple generators must be synchronized. Siglent's [multi-generator synchronization note](https://siglentna.com/application-note/multi-generator-synchronization/) does not qualify synchronization by playback mode, so treat this as an empirical limitation of the tested SDG2042X hardware/firmware rather than a universal vendor specification.

## Physical-output behavior

For both mixed classes:

1. All rack `setWrite` calls record targets without touching the outputs.
2. On the first `setCheck`, C1 and C2 are turned off for the update.
3. One mixed waveform is synthesized and uploaded under a single waveform name.
4. The waveform is selected on both physical outputs and their amplitudes are updated.
5. C1 and C2 are turned on together and checked before the applied-settings cache is advanced.

C2 is configured with inverted polarity after reset, while C1 retains normal polarity.

The pure class only reconfigures a physical output whose target changed. It checks both output states against the requested amplitudes. This confirms output state only; the applied tone settings remain a record of successful commands, not waveform or amplitude readback.

## DDS timebase and CASCADE setup

The mixed and native pure classes set both channels to the selected reference oscillator. Mixed configures CASCADE after its first waveform upload; pure configures CASCADE after its initial native SINE settings.

- `internalTimebase = true` selects the internal oscillator and CASCADE `MASTER` mode.
- `internalTimebase = false` selects the external oscillator and CASCADE `SLAVE` mode.

`cascadeResyncOnMaster()` implements the raw mixed master action by cycling CASCADE off and on; requesting it on a slave is an error. The virtual instrument requests it through the raw `resync` rack channel after either generator changes. For a batch changing both devices, their updates and checks finish before one master resync. Recipe initialization requests `mix_resync` after both physical generators and the protective virtual channels exist. Raw driver updates alone do not coordinate synchronization.

The [SDG2000X manual EN03A](https://www.int.siglent.com/u_file/download/26_05_20/SDG2000X_UserManual_EN03A.pdf), section 12.11, specifies enabling the outputs before synchronizing from the master. It gives no narrower waveform-upload rule. The [Siglent application note](https://siglentna.com/application-note/multi-generator-synchronization/) calls for synchronization again after changing settings. The project's existing OFF/ON method remains empirical: the [programming guide E05C](https://www.int.siglent.com/u_file/download/24_06_07/SDG_Programming%20Guide_PG02-E05C.pdf), section 3.44, documents CASCADE state/mode commands but does not explicitly equate that cycle with the front-panel Sync Devices action. Output-state verification does not measure phase coherence.

## Selecting rack-visible mixed tones

The top-level `n_tones` setting in `demos/demo.m` controls how many DDS amplitude/phase/frequency triplets are added to the rack. All 72 on/off controls and both vectors are available. With protection enabled, the physical generator is named `SDG2042X_mixed_raw`; the virtual wrapper takes `SDG2042X_mixed` and the usual `mix_*` channel names:

```matlab
n_tones = 10; % DDS: 1-72

for i = 1:n_tones
    recipe.addChannel("SDG2042X_mixed", "amplitude_" + string(i), "mix_A_" + string(i));
    recipe.addChannel("SDG2042X_mixed", "phase_" + string(i), "mix_Th_" + string(i));
    recipe.addChannel("SDG2042X_mixed", "frequency_" + string(i), "mix_f_" + string(i));
end
recipe.addChannel("SDG2042X_mixed", "global_phase_offset", "mix_Th");
```

The TARB block retains its 25-tone implementation and `mixTARB_*` names. The pure instrument always adds its two physical tone groups and does not use `n_tones`. With mixed enabled, the `pure_A_N`, `pure_Th_N`, `pure_f_N`, `pure_Th` and `pure_settings` rack aliases belong to the same mixed virtual controller. With only pure enabled, scalar aliases use the standalone raw native generator with internal timebase; there is no mixed master to resynchronize.

## Protected DDS updates and CSV loading

[`virtualInstrument_SDG2042X_mixed`](../code/instruments/virtualInstrument_SDG2042X_mixed.m) batches mixed and pure targets until set-check:

1. Set `R_pot1` and `R_pot2` to nominal 0 ohms and wait for their checks.
2. Reconcile both raw targets, program changed or incompletely applied outputs, and wait for their checks.
3. Request one mixed-master resync and check command completion.
4. Wait `settleSeconds` (default 5), then restore both pots to 1000 ohms.
5. Publish the virtual applied-settings caches.

An upload, generator-check or resync failure prevents restoration; the pots remain grounded and the virtual reads retain the last completed batch. A failure during pot restoration is reported and may leave the pots partly restored. An explicitly empty `potChannelNames` disables grounding. Keep `requireSetCheck=true` for the raw generators, virtual controller and servos.

After partial I/O, the next update reconciles both targets again, even if the requested value returns to the last completed setting. Raw drivers remember incomplete programming so an old cached value cannot skip the necessary hardware restoration. A failed master resync remains pending until the explicit resync step, after both generators finish.

The constructor options are `waveformChannelName` (default `SDG2042X_mixed_raw_waveform`), `resyncChannelName` (default `SDG2042X_mixed_raw_resync`), `pureSettingsChannelName` (default empty for mixed-only operation), `potChannelNames` and `settleSeconds`. The recipe passes `SDG2042X_pure_raw_settings` when pure is enabled. `groundDuringMixedUpload` is retained as a setup flag and now protects **both** mixed and pure changes through the controller.

Use one batch when changing both generators:

```matlab
smset(["mix_f_1", "pure_f_1"], [30, 30]); % One protected update and master resync.
smset("pure_f_2", 70);                   % Also resyncs the mixed master.
smset("mix_resync", 1);                 % Explicit protected resync.
```

This uses the existing rack set-write/set-check batching; no engine callback or cross-device handle is needed.

The setup grounds the physical servos before constructing the generators, since the recipe builds physical instruments before virtual ones. Servo-pot resistance is inferred from calibrated angle endpoints, not electrically measured. Raw generator writes bypass protection and automatic resync and can make the virtual cache stale. Use the public virtual channels for synchronized operation.

`instrument_ST3215HS` accepts the setup's `baudRate`, `bootWaitSeconds`, `bridgeId`, and per-servo `softMin_N_deg`/`softMax_N_deg`. Transport failures invalidate the serial connection; the next operation reopens the same port and the existing rack retry resends the transaction. No additional transaction retry loop is added. For the identified ESP32 bridge, reopening resets the adapter into normal boot and verifies its six-digit identity banner. This uses the [Waveshare board's documented reset circuit](https://files.waveshare.com/wiki/Servo-Driver-with-ESP32/Servo_Driver_with_ESP32.pdf). Missing or mismatched identity fails explicitly. Direct serial adapters with an empty `bridgeId` do not use the reset/banner protocol.

[`smloadSDG2042XCSV`](../code/convenient%20functions/smloadSDG2042XCSV.m) reads a file on the client and calls `smset` once on `<instrumentFriendlyName>_waveform`. It does not evaluate code on the engine or load a file there:

```matlab
smloadSDG2042XCSV(); % Open a client-side CSV file picker.
smloadSDG2042XCSV("tones.csv"); % SDG2042X_mixed_waveform
smloadSDG2042XCSV("tones.csv", "otherMixed"); % otherMixed_waveform
smloadSDG2042XCSV("", "otherMixed"); % File picker, custom instrument name.
```

Canceling the picker returns an empty table and makes no instrument changes. An explicit filename skips the picker. File parsing, validation and the single `smset` call all run on the client.

Register that vector channel name when customizing the instrument friendly name. CSV files have exactly the headers `frequency_Hz,amplitude_Vpp,phase_deg`, in any column order, and 1–72 numeric rows. Frequencies must be positive, amplitudes nonnegative and phases either 0 or 180 degrees; all values must be finite. Each row enables one tone, unused slots are zeroed and disabled, and global phase resets to zero. Scalar phase controls still accept arbitrary finite degrees. Choose frequencies on the waveform's fundamental grid, below its sample-rate Nyquist limit, as described above.

[`virtualInstrument_SDG2042X_nTones`](../code/instruments/virtualInstrument_SDG2042X_nTones.m) exposes the scan channel `n_tones` (integer 0–70). It controls only `on_3` through `on_72`. For example `smset("n_tones", 2)` enables tones 3 and 4 and disables 5–72 without changing tones 1 or 2 or any tone's stored amplitude/phase/frequency. Reads report the number enabled among tones 3–72. This channel is distinct from the setup script's `n_tones` variable, which chooses how many scalar triplets to register.

## Operational notes

- A set-write is a lightweight target-cache update. The set-check phase performs the required waveform upload or native SINE configuration; both mixed outputs are briefly disabled once for the complete pending batch.
- The instrument classes set `writeCommandInterval = seconds(5)` as a conservative communication-stability guard. SDG cache-only set-writes and already-reconciled set-checks opt out of that gate, so a large tone batch is not serialized by 5-second waits. The gate still applies to set-checks that perform an upload, and it paces the framework transaction rather than every internal SCPI line; see [Measurement engine architecture](MEASUREMENT_ENGINE_ARCHITECTURE.md).
- Cached channel reads report the last successfully applied settings but do not prove the present hardware waveform if the generator was changed outside this class.
- Use integer multiples of the upload fundamental to avoid a discontinuity at the waveform boundary.
- Keep `waveformArraySize * uploadFundamentalFrequencyHz < 1.2e9` when using TARB.
- If DDS initialization fails specifically on `SRATE MODE,DDS`, check the connected unit's firmware support for that command.

## Verification and limits

Verified in MATLAB R2025b on 2026-11-14: the hardware-free SDG/array regression checks and all 11 servo recovery tests passed. Coverage includes native C1/C2 commands, phase wrapping, zero-amplitude OFF behavior, direct Vpp, 72-tone synthesis, CSV via real client `smset`, one shared resync after both raw updates, pure-only resync, protection/caches on injected failures, restoration after partial I/O, tone-count sweeps, and recipe channel routing. Array checks include actual recipe construction, `smeval` array replacement, mutable destination, write-only errors and out-of-range no-ops. The original main script's 111 flags/address assignments were compared against the supplied file and retained.

These tests do not operate the connected generators or servos. Phase coherence after CASCADE cycling, output amplitudes, servo endpoints and USB reconnection on the real setup still require hardware verification. The manuals do not establish that every waveform edit requires resync; the conservative policy here is to request it after every changed mixed or pure batch. No engine or TARB implementation is changed.
