# Strain Controller Control Flow

This diagram summarizes [instrument_strainController.m](../code/instruments/@instrument_strainController/instrument_strainController.m) and [strainWatchdog.m](../code/instruments/@instrument_strainController/private/strainWatchdog.m).

For the Montana strain setup, stop all scans before calling [`smstrainwarmup()`](../code/smbridge/smstrainwarmup.m). It zeros `activeControl`, `V_str_i` and `V_str_o`, starts warmup and waits up to six hours for the transition from `WarmingUp` to `Ready`. It then starts pump down with three nitrogen purges and no bakeout. The call returns when pump down starts.

Simplifications used here:
- Treat the actuator as a single piezo voltage `V_piezo`.
- Ignore the real outer/inner split (`V_str_o`, `V_str_i`).
- Ignore the real "ramp to anchor point first" branch logic.
- Keep the real asynchronous command path, measurement path, bounds update, and error-to-voltage stepping behavior.

## Block Diagram

```mermaid
flowchart TD
    A[User / scan engine<br/>smset or rackSet on del_d, T, activeControl] --> B[instrument_strainController wrapper<br/>dogSet / dogGet / dogCheck]
    B --> C[strainWatchdog command handler]

    C --> D{Command type?}
    D -->|SET del_d| E[Update displacement target]
    D -->|SET T| F[Update temperature target<br/>write immediately if control is off]
    D -->|SET activeControl = 1| G[Validate calibration params and tare<br/>Seed target from current del_d]
    D -->|GET / CHECK| H[Return cached controlled values<br/>or direct hardware reads]

    G --> I
    E --> I
    F --> I

    I{activeControl on?}
    I -->|No| J[Idle loop<br/>only service commands]
    I -->|Yes| K[Apply new targets<br/>If T target changed: rackSetWrite T]

    K --> L[Acquire feedback<br/>rackGet CpQ, piezo V/I, T]
    L --> M[Compute state<br/>C = C_comp Cp,Q<br/>d = C2d C<br/>del_d = d - d_0]
    M --> N[Compute error<br/>e = del_d_target - del_d]
    N --> O[Check safety / termination flags<br/>stall or overload<br/>voltage-limit reached<br/>within del_d tolerance]
    O --> P[Update temperature-based voltage bounds<br/>V_min(T), V_max(T)]
    P --> Q[Choose next voltage move<br/>If e > 0 step V_piezo toward V_max<br/>If e < 0 step V_piezo toward V_min<br/>step size = min 0.5 V, |e| * gain]
    Q --> R[Clamp to allowed bounds]
    R --> S[rackSetWrite V_piezo]
    S --> T[Update atTarget flag<br/>true if tolerance reached, saturated, or overloaded]
    T --> U[Log sample to timetable]
    U --> I

    H --> I
    J --> I
```

## What This Means In Practice

- `smset("del_d", target)` does not directly talk to the piezo supply. It updates the watchdog target, and the watchdog loop decides the next voltage step.
- The controller is feedback-based, not open-loop: it reads `Cp` and `Q`, compensates them, converts to displacement, compares against `d_0`, and then updates the piezo voltage.
- Temperature is part of the control path because the allowed piezo voltage window is recomputed from `T`.
- The controller does not continuously solve for a voltage from displacement. It nudges the voltage toward a temperature-safe limit in bounded steps, using error magnitude to soften the step near target.
- In the real implementation, that final "Choose next voltage move" block is split across outer/inner piezos plus anchor-point logic. This diagram intentionally collapses all of that into one actuator.

## Code map

| Component | Source |
| --- | --- |
| Controller | [Worker startup](../code/instruments/@instrument_strainController/instrument_strainController.m#L74) · [Rack channels](../code/instruments/@instrument_strainController/instrument_strainController.m#L119) · [Read, set and check requests](../code/instruments/@instrument_strainController/instrument_strainController.m#L383) |
| Watchdog loop | [Pending commands](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L250) · [Measurements](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L267) · [Overload and target checks](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L287) |
| Actuators | [Inner and outer voltage decisions](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L330) · [Ramp to the anchor point](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L370) |
| Control commands | [Direct access](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L570) · [Active control and tare](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L615) |
| Conversions | [Voltage bounds](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L817) · [Displacement](../code/instruments/@instrument_strainController/private/strainWatchdog.m#L848) |
