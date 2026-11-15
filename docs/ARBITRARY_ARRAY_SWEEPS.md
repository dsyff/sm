# Arbitrary array sweeps

**Use virtual instruments for functionality beyond simple device get/set.** `virtualInstrument_array` maps a normal scan's integer index to an arbitrary list of scalar setpoints, using existing rack APIs. The engine and GUI keep their usual evenly spaced scan ranges.

## Setup

Add the destination channel before this virtual instrument. The demo and local main script include an optional `virtual_array_Use` block with configurable `virtual_array_channel` and `virtual_array_values`.

```matlab
recipe.addVirtualInstrument("handle_virtual_array", "virtualInstrument_array", ...
    "virtual_array", "virtual_array", ...
    setChannelName = "pure_f_2", values = [30, 70, 40, 70]);
recipe.addChannel("virtual_array", "index", "array_index");
```

The local channel is named `index`; `array_index` is its rack alias. It is **write-only**. Leave its ramp rate and software bounds unset, as above. Set-check remains enabled by default and checks the destination through the rack. Register the array instrument after its destination's physical or virtual instrument.

## Use and reconfigure

```matlab
smset("array_index", 2); % Sets pure_f_2 to 70.

% Replace the array on the engine worker; this does not set the destination.
smeval("handle_virtual_array.setValues([30 45 90 60]);");

% Change the destination through the existing public-property interface.
smset("virtual_array", "setChannelName", "pure_f_1");
smset("array_index", 3); % Sets the new destination to 90.
```

For direct local use, call `handle_virtual_array.setValues(values)` and assign its `setChannelName` property. `values` is readable but replaced through `setValues`. Row and column vectors are accepted and stored as a column. Values must be finite and real; empty clears the array.

## Scan behavior

In the scan GUI, choose `array_index` as the set channel, use range **1 to N**, and set **N points**, where N is the array length. The scan then visits the array in its supplied order; repeats and nonmonotonic values are allowed. For example, `[30 70 40 70]` uses range `[1 4]` with 4 points. Reverse the index range to visit the list backward.

- Indices are MATLAB-style, 1-based integers. Zero, negative integers and integers greater than N do nothing: no destination read, write or check. An empty array makes every integer index a no-op.
- Fractional, nonfinite or complex indices raise a clear error. Do not ramp the index.
- Reading `index` raises a write-only error. Do not select it as a get channel or an unchecked finish-action read.
- Destination limits, ramps and set-check behavior remain the responsibility of the existing rack and destination instrument. No retry loop is added here.
- Changing the array or destination alone makes no hardware request. The next valid index uses the new configuration. A pending check remains tied to the destination actually written.
- Avoid targeting the array's own index channel, directly or through a cycle of virtual instruments.

For synchronized SDGs, target the public `pure_*` or `mix_*` channels. That preserves the shared protection and automatic master resync described in [SDG2042X synchronized outputs](SDG2042X_WAVEFORM_GENERATORS.md).

Scan axes record the index. Add the destination as a get channel when you also want its applied values recorded; retain the configured array with your experiment setup for interpretation.
