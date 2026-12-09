# Electronic breakout box 4x8

The complete board and firmware reference is the
[class-folder README](../code/instruments/@instrument_breakoutBox4x8/README.md).
It covers the PCB wiring, 32 latching relays and 64 coil outputs, power and
timing limits, current protocol, and the changes needed for a future full
`2^(4*8)` independent-crosspoint driver.

- [MATLAB class: instrument_breakoutBox4x8](../code/instruments/@instrument_breakoutBox4x8/instrument_breakoutBox4x8.m)
- [Bundled Arduino sketch](../code/instruments/@instrument_breakoutBox4x8/arduino/breakout_box_4x8/breakout_box_4x8.ino)
- [Main setup demo](../demos/demo.m): set `BreakoutBox4x8_COM`, then enable
  `BreakoutBox4x8_Use`. It registers read/write channels M1..M4, M and nPins.
  Also enable `counter_Use` when using the saved circuit scan.
- [401-circuit setup demo](../demos/demo_breakoutBox4x8_401.m) and its
  [saved scan definition](../demos/demo_breakoutBox4x8_401_scan.mat): the script
  enables the board and existing `instrument_counter`, then loads `scan`
  from the MAT file. Acquisition
  starts only from the GUI or after running the commented `engine.run` line.
  The scan repeats an eight-point circuit 401 times and reads M at all 3208
  points. It has no finish/cancel set actions and leaves the last connections
  in place.

M1..M4 reserve literal zero for float; all other integers wrap over `1..nPins`.
`nPins` defaults to 8. For a device wired to contacts 1..6, use `smset("nPins", 6)`;
7 then selects 1, -1 selects 5, and ±6 select 6. `smget("nPins")` reads the
setting. Changing it affects future route writes only; existing connections
and their readbacks stay unchanged. No firmware update is required.
`M` reads `[M1; M2; M3; M4]` and accepts a four-element row or column vector
with the same rule applied elementwise. Use
`smset("M", [1 6 2 5])` for a grouped update or `smset("M", zeros(4,1))`
to float all four pins. An `M` write uses one firmware `A` command and makes
all new connections before opening any old connection.
Protocol 2 leaves latching contacts untouched at startup, on close and after
communication failures. After a controller reset, unknown rows read as NaN
until explicitly set. A nonzero set closes the requested contact before
opening other possible contacts in that row. Float requires an explicit zero
or reset command. Protocol 2 was installed and checked on COM3 on 2026-11-06
with the sample disconnected. Other units still running protocol 1 float on
reset/open and require a safe hardware transition before updating.
The eight-point inner loop uses editable linear endpoint pairs M1=`[1 8]`,
M2=`[6 13]`, M3=`[2 9]`, M4=`[5 12]` in `[S D A B]` order, starting from
the user-defined geometry `[1 6 2 5]`. These numeric pairs are stored in
`setchanranges`; the outer loop sets `count` over `[1 401]` with 401 points.
The saved scan sets scalar M1..M4 because GUI scan set channels are scalar;
direct rack calls and `smset` can set the vector `M` channel.

The former recipe-building demo was removed. The main demo remains the general
setup entry point; the separate script prepares this board, counter and scan.
The former `instrument_breakoutBox` class is now
`instrument_breakoutBox4x8`; update local recipes to use the explicit name.

## Historical verification on 2026-11-05

Live protocol checks passed all 36 row/destination choices, eight rotations,
invalid-command rejection and 500 state queries. Safe and turbo eight-point
scans passed in 1.053 s and 0.629 s. The 401-point turbo scan passed in
30.804 s (76.819 ms/point), with setcheck and all four readbacks enabled.
Each scan finished at commanded state `[0 0 0 0]`.
These timings used the earlier `[1 5 2 4]` starting geometry and combined
four-row command path. The current
saved scan uses four separate M-channel transactions per point; its performance
must be measured separately.

Working results remain under `temp/breakout_box`, with delivery copies under
the electronic breakout-box project's `software/validation/2026-11-05`.
These tests verified firmware state and shift-chain communication, not physical
contact continuity or sample transport. The initial P269/E4 event and later
successful P509 reading are retained in the validation history; its cause was
not established.
