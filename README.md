# Viterbi Decoder in SystemVerilog

[![CI](https://github.com/inQuitiVe/Viterbi_Decoder/actions/workflows/ci.yml/badge.svg)](https://github.com/inQuitiVe/Viterbi_Decoder/actions/workflows/ci.yml)

**Why it is needed.** A noisy channel flips bits, and in an uncoded message every flipped bit is a wrong bit. A convolutional code adds the redundancy to repair them by sending two bits for each message bit. The receiver then has to find the most likely message while a new symbol arrives every clock cycle. This decoder does that in hardware and delivers one decoded bit per cycle.

**What I contributed.** I completed the decoder from a course skeleton. My first version passed the course test, which scores only 256 bits. I then wrote a test with longer messages, and it failed even without noise. The decoder recovers bits by walking backward through blocks of 1024 (*trace-back*), and each block started from a stale state, so its last bits could be wrong. Now the second trace-back unit first walks the newer block to find the right state:

| Test | First version | Now |
|---|---|---|
| Course test, 256 bits, no channel errors | 0 wrong bits | 0 wrong bits |
| My test, 20 messages of 8192 bits, no channel errors | 250 wrong bits, in all 20 messages | **0 wrong of 163,840 bits** |

**What it corrects.** With one bit flipped in every 8th symbol, 30 symbols of the test window are corrupted and all 256 message bits are still correct. At the same average rate but at random positions, 25 corrupted symbols leave 3 wrong bits. In exchange, the channel carries two bits per message bit, and each decoded bit arrives 4104 cycles after it was sent.

## At a glance

| Property | Value |
|---|---|
| Code | Convolutional, 8 states, rate 1/2 (each message bit is sent as one 2-bit symbol) |
| Throughput | 1 decoded bit per cycle |
| Latency | 4104 cycles from message bit to decoded bit, encoder included |
| Error tolerance | Any 2 flipped bits isolated from other errors; also 3 when they hit the same bit of 3 symbols in a row (bursts 32 symbols apart) |
| Logic | 224 flip-flops, 970 combinational cells (Yosys 0.72, generic gates) |
| Memory | 34 Kbit in six RAMs |
| Verification | 41 of 41 error-injection runs match Xcelium; 0 wrong of 163,840 random bits |

```mermaid
flowchart TB
    subgraph link [Test channel]
        direction LR
        enc["Encoder"] --> ch["Error injection"]
    end
    subgraph decoder [Decoder]
        direction LR
        bmc["8x BMC<br/>branch metrics"] --> acs["8x ACS<br/>add-compare-select"]
        acs --> tm["4x trellis RAM<br/>1024 x 8"]
        tm --> tbu["2x TBU<br/>trace-back"]
        tbu --> dm["2x display RAM<br/>1024 x 1"]
    end
    link -->|"2 bits per cycle"| decoder
    decoder -->|"1 bit per cycle"| out["Decoded message"]
```

## What I did

| Stage | Work | Where |
|---|---|---|
| Architecture | Given by the course (see [Credits](#credits)) | |
| Design | Completed the BMC, ACS, TBU and RAM modules and the top-level integration from a course skeleton | `rtl/` |
| Debug | Found and fixed the wrong bits at block boundaries, which the course testbench does not reach | `rtl/tbu.sv` |
| Verification | Wrote 19 error-injection channels and a long-message test, and automated the regression | `channel/`, `tb/`, `Makefile` |
| Synthesis | Made the RTL synthesizable in Yosys | `make synth` |

## Architecture

The decoder tracks the most likely path through the *trellis*, the graph of encoder state transitions over time.

1. **BMC** computes how far each received symbol is from the symbol each transition would have sent.
2. **ACS** adds that distance to the running cost of each path and keeps the cheaper of the two paths entering each state. It stores 8 decisions per cycle, one per state.
3. **TBU** walks the stored decisions backward to recover the message bits.

Trace-back reads decisions in the reverse of the order in which they were written, so it cannot share a bank with the incoming stream. Four trellis banks rotate every 1024 cycles, which lets the decoder accept a new symbol every cycle:

| Phase | Write | Read | Idle |
|---|---|---|---|
| 0 | A | B, D | C |
| 1 | B | A, C | D |
| 2 | C | B, D | A |
| 3 | D | A, C | B |

## Design

**Trace-back warm-up** (`rtl/tbu.sv`). A block can only be decoded from the correct ending state. One TBU walks the newer block to find that state, while the other walks the older block and emits its bits. The two then swap roles. Without the warm-up, up to 3 of the last 6 bits of a block were wrong even on an error-free channel.

**Output reordering** (`rtl/decoder.sv`). Trace-back emits bits in reverse order. Two display RAMs swap roles each phase and restore the original order.

**Bounded path metrics** (`rtl/decoder.sv`). Path costs grow with every channel error, but only their differences matter. When all eight 8-bit costs reach 128, the decoder subtracts 128 from each one.

## Verification

| What is tested | How | Result | Command |
|---|---|---|---|
| Error-free channel | 256 bits scored | 256 correct | `make` |
| Error injection | 41 runs, every scored bit compared with recordings of this decoder in Cadence Xcelium 20.09 | 41 of 41 match | `make check` |
| Block boundaries | 20 random messages of 8192 bits, every bit checked | 0 wrong of 163,840 | `make long` |
| Lint | Verilator `-Wall`, two warning types waived in the `Makefile` | Clean | `make lint` |
| Synthesis | Yosys, RAMs kept as macros | Passes | `make synth` |

CI runs every row on each pull request and each push to `main`. Results above were measured with Icarus Verilog 13.0, Verilator 5.054 and Yosys 0.72.

**Not covered:** timing analysis, FPGA or ASIC implementation, and gate-level simulation. The `SIM=xrun` option has not been re-run since the Makefile was rewritten.

On an error-free channel, the correct path never accumulates cost, so one of the eight path costs is always 0:

![Path costs of the eight ACS units on an error-free channel](results/waveform_clean.png)

## Results

The testbench scores the first 256 bits of one fixed message. Both tables list wrong bits out of 256, and `results/summary.csv` holds all 41 runs.

**Burst length.** Bursts repeat every 32 symbols. In every sweep, the first errors appear at 4 flipped bits per burst, whether the flips hit one bit of 4 symbols or both bits of 2 symbols.

| Symbols per burst | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| Bit 0 flipped (`2c`) | 0 | 0 | 0 | **24** | 49 | 49 | 49 | 49 |
| Bit 1 flipped (`2d`) | 0 | 0 | 0 | **13** | 15 | 21 | 21 | 21 |
| Both bits flipped (`2e`) | 0 | **18** | 26 | 21 | 28 | 28 | 41 | 42 |

Any two valid encoder outputs differ in at least 6 bits (free distance 6), which guarantees correction of 2 flipped bits that are isolated from other errors. In these sweeps it also corrects 3 flips of the same bit in consecutive symbols. This does not hold for 3 flips at arbitrary positions.

**Even and random spacing.** The decoder corrects all five patterns below the burst limit when they are evenly spaced. Random spacing breaks four of the five with fewer corrupted symbols, because some errors land close together. Parentheses give the corrupted symbols in the scored window.

| Pattern | Average spacing (symbols) | Even (`2a`) | Random (`2b`) |
|---|---|---|---|
| Bit 0, single | 8 | 0 (30) | 3 (25) |
| Bit 1, single | 8 | 0 (30) | 0 (25) |
| Both bits, single | 16 | 0 (15) | 7 (7) |
| Bit 0, 2 in a row | 16 | 0 (30) | 6 (12) |
| Bit 1, 2 in a row | 16 | 0 (30) | 2 (12) |
| Bit 0, 4 in a row | 32 | 24 (28) | 13 (12) |
| Bit 1, 4 in a row | 32 | 13 (28) | 5 (12) |
| Both bits, 2 in a row | 32 | 18 (14) | 6 (6) |

## Run it

Needs [Icarus Verilog](https://github.com/steveicarus/iverilog) and `make`. Lint and synthesis also need Verilator and Yosys.

```bash
git clone https://github.com/inQuitiVe/Viterbi_Decoder.git
cd Viterbi_Decoder
make                # error-free channel
make sim TEST=2a6   # one error-injection run
make -j8 check      # all 41 runs
make waves          # writes build/waves.vcd
```

Tests `2a1`-`2a8` space errors evenly and `2b1`-`2b8` are their random versions, both in the order of the table above. `2c_bN`, `2d_bN` and `2e_bN` inject bursts of N symbols.

```
rtl/       decoder
channel/   channel models, one per error pattern
tb/        encoder and self-checking testbenches
results/   summary table, waveform, Xcelium transcripts
```

## Credits

Final project of UCSD ECE 111. The course supplied the architecture, the encoder, the 256-bit testbench, a skeleton of the decoder modules, an example channel and the experiment plan. The course handouts are not included.
