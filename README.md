# Viterbi Decoder in SystemVerilog

A noisy channel flips bits, and a convolutional code lets the receiver recover them. This project implements a Viterbi decoder for an 8-state, rate-1/2 code, where the encoder turns each message bit into one 2-bit symbol. It then measures how many consecutive errors the decoder can absorb before its output breaks.

**Main result:** with evenly spaced bursts, the decoder corrects 3 flipped channel bits per burst. In every sweep, the first decoding errors appear at 4 flipped bits per burst, whether the flips hit one bit of 4 symbols or both bits of 2 symbols.

## Quick start

Needs [Icarus Verilog](https://github.com/steveicarus/iverilog) and `make`. Lint and synthesis also need Verilator and Yosys.

```bash
make                # error-free channel: 256 of 256 bits decoded
make sim TEST=2a6   # one error-injection experiment
make -j8 check      # all 41 experiments, compared with the recorded results
make long           # 20 random 8192-bit messages, every bit checked
make lint           # Verilator
make synth          # Yosys, generic gates
make waves          # writes build/waves.vcd
```

`make check` compares every decoded bit with transcripts recorded in Cadence Xcelium 20.09 (`results/xcelium/`). All 41 experiments match in Icarus Verilog 13.0. `SIM=xrun` selects Xcelium; that path has not been re-run since the Makefile was rewritten.

The course testbench scores 256 bits and never reaches the end of a 1024-bit block. `make long` covers those boundaries, where it exposed wrong bits caused by a missing trace-back warm-up. With the fix, all 163,840 bits decode correctly.

Experiment names follow the course handout: `2a1`-`2a8` are evenly spaced errors, `2b1`-`2b8` are their random versions, and `2c_bN`, `2d_bN` and `2e_bN` are bursts of N symbols.

## Architecture

```mermaid
flowchart LR
    enc["Encoder<br/>8 states, rate 1/2"] --> ch["Channel<br/>error injection"]
    ch -->|"2 bits/cycle"| bmc
    subgraph decoder
        bmc["8x BMC<br/>branch metrics"] --> acs["8x ACS<br/>add-compare-select"]
        acs -->|"8 decisions/cycle"| tm["4x trellis RAM<br/>1024 x 8"]
        tm --> tbu["2x TBU<br/>trace-back"]
        tbu --> dm["2x display RAM<br/>1024 x 1"]
    end
    dm --> out["Decoded bit"]
```

| Block | File | Role |
|---|---|---|
| Branch metric (BMC) | `rtl/bmc0.sv` | Hamming distance between the received pair and each branch's expected pair |
| Add-compare-select (ACS) | `rtl/ACS.sv` | Keeps the cheaper of the two paths entering each state |
| Trace-back unit (TBU) | `rtl/tbu.sv` | Walks the stored decisions backward to recover the message |
| Memories | `rtl/mem_8x1024.sv`, `rtl/mem_1x1024.sv` | Trellis decisions and decoded bits |
| Top level | `rtl/decoder.sv` | Path metrics, bank rotation and output alignment |

**Bank rotation.** The trellis is the graph of state transitions over time, and trace-back walks it from the newest decision to the oldest. Trace-back therefore reads decisions in the reverse of the order in which they were written, so it cannot share a bank with the incoming stream. Four trellis banks rotate every 1024 cycles, which lets the decoder accept a new symbol every cycle:

| Phase | Write | Read | Idle |
|---|---|---|---|
| 0 | A | B, D | C |
| 1 | B | A, C | D |
| 2 | C | B, D | A |
| 3 | D | A, C | B |

Trace-back needs two banks at once. One unit walks the newer block only to find the correct starting state, while the other walks the older block and emits its decoded bits. The two units then swap roles.

Trace-back produces bits in reverse order. The two display RAMs swap roles each phase and restore the original order. Latency is about four phases, or 4100 cycles.

**Bounded path metrics.** Path metrics grow with every channel error, but only their differences matter. When all eight 8-bit metrics reach 128, the decoder subtracts 128 from each one.

On an error-free channel, the correct path never accumulates cost, so one of the eight path metrics is always 0:

![Path metrics of the eight ACS units on an error-free channel](results/waveform_clean.png)

**Synthesis.** Yosys maps the decoder logic to 224 flip-flops and 970 combinational cells (generic gates, with the six RAMs kept as macros).

## Error-injection results

Each channel file in `channel/` flips encoder output bits in a different pattern. The testbench scores the first 256 decoded bits of one fixed message. `results/summary.csv` holds all 41 results.

### Burst length

Bursts repeat every 32 symbols. The table lists wrong bits out of 256.

| Symbols per burst | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| Bit 0 flipped (`2c`) | 0 | 0 | 0 | **24** | 49 | 49 | 49 | 49 |
| Bit 1 flipped (`2d`) | 0 | 0 | 0 | **13** | 15 | 21 | 21 | 21 |
| Both bits flipped (`2e`) | 0 | **18** | 26 | 21 | 28 | 28 | 41 | 42 |

Any two valid encoder output sequences differ in at least 6 bits (free distance 6), which guarantees correction of any 2 flipped bits that are isolated from other errors. The decoder does better on these bursts: it corrects 3 flipped bits and starts to fail at 4.

### Even and random spacing

Even and random patterns are designed for the same long-run error rate, 1 flipped bit in 16, but the random runs place fewer errors in the short scored window. The table lists wrong bits out of 256, with the corrupted symbols in that window in parentheses.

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

Spacing decides whether the decoder recovers. It corrects all five patterns below the burst limit when they are evenly spaced. Random spacing breaks four of the five with fewer corrupted symbols, because some errors land close together.

## Repository layout

```
rtl/       decoder
channel/   one channel model per experiment
tb/        encoder and self-checking testbenches
results/   summary table, waveform, Xcelium transcripts
```

## Origin

This was the final project of UCSD ECE 111. The course supplied the encoder, the 256-bit testbench, a skeleton of the decoder modules, the first channel model and the experiment plan. I completed the decoder modules, wrote the other channel models and ran the experiments. The course handouts are not included.
