# Viterbi decoder: simulation, lint and synthesis
#
#   make                 error-free channel only
#   make sim TEST=2a6    one experiment (clean, 2a1-2a8, 2b1-2b8, 2c_bN, 2d_bN, 2e_bN)
#   make -j8 check       all 41 experiments, compared with results/xcelium
#   make long            long random messages, every bit checked (Icarus only)
#   make -j8 summary     all 41 experiments, written to build/summary.csv
#   make waves           error-free channel, dumps build/waves.vcd
#   make lint            Verilator lint of the decoder
#   make synth           Yosys synthesis of the decoder logic to generic gates
#   make clean
#
# SIM=iverilog (default) or SIM=xrun (Cadence Xcelium).

SIM ?= iverilog

B       := build
RTL     := $(addprefix rtl/,mem_8x1024.sv mem_1x1024.sv bmc0.sv ACS.sv tbu.sv decoder.sv)
TB      := tb/encoder.sv tb/viterbi_tx_rx_tb.sv
SHIM    := tb/iverilog_shim.sv
TB_TOP  := viterbi_tx_rx_tb

BURSTS  := 1 2 3 4 5 6 7 8
TESTS   := clean \
           $(foreach n,1 2 3 4 5 6 7 8,2a$(n)) \
           $(foreach n,1 2 3 4 5 6 7 8,2b$(n)) \
           $(foreach t,2c 2d 2e,$(foreach b,$(BURSTS),$(t)_b$(b)))
TEST    ?= clean

# 2c_b4 -> channel file 2c, burst length 4
chan     = channel/viterbi_tx_rx_$(firstword $(subst _b, ,$(1))).sv
burst    = $(word 2,$(subst _b, ,$(1)))

.PHONY: sim check long summary waves lint synth clean
.DELETE_ON_ERROR:
.SECONDARY:

sim: $(B)/$(TEST).log
	@grep corrupted_bits $<

ifeq ($(SIM),xrun)
.NOTPARALLEL:
$(B)/%.log: $(RTL) $(TB) $(wildcard channel/*.sv) | $(B)
	xrun -sv -timescale 1ns/1ps -access +rwc -exit -log $@ \
	    $(if $(call burst,$*),-defparam $(TB_TOP).vtr.BURST_LEN=$(call burst,$*)) \
	    $(RTL) $(call chan,$*) $(TB)
	@grep -q corrupted_bits $@

waves: | $(B)
	xrun -sv -timescale 1ns/1ps -access +rwc -exit -log $(B)/waves.log -define DUMP_VCD \
	    $(RTL) $(call chan,clean) $(TB)
	mv waves.vcd $(B)/
else
$(B)/%.vvp: $(RTL) $(TB) $(SHIM) $(wildcard channel/*.sv) | $(B)
	iverilog -g2012 $(if $(call burst,$*),-DBURST_LEN=$(call burst,$*)) -o $@ \
	    $(SHIM) $(RTL) $(call chan,$*) $(TB)

$(B)/%.log: $(B)/%.vvp
	vvp -n $< > $@
	@grep -q corrupted_bits $@

waves: | $(B)
	iverilog -g2012 -DDUMP_VCD -o $(B)/waves.vvp $(SHIM) $(RTL) $(call chan,clean) $(TB)
	cd $(B) && vvp -n waves.vvp > waves.log
endif

# Every decoded bit and the final score must match the recorded Xcelium run.
RESULT  := grep -E '^(word_count|yaa!|boo!|corrupted_bits)'

$(B)/%.ok: $(B)/%.log results/xcelium/%.txt
	@$(RESULT) results/xcelium/$*.txt | tr -d '\r' > $(B)/$*.want
	@$(RESULT) $< | tr -d '\r' > $(B)/$*.got
	@diff $(B)/$*.want $(B)/$*.got > $(B)/$*.diff || { echo "FAIL $*"; head -5 $(B)/$*.diff; exit 1; }
	@echo "match $*"; touch $@

check: $(TESTS:%=$(B)/%.ok)
	@echo "$(words $(TESTS)) of $(words $(TESTS)) experiments match results/xcelium"

long: | $(B)
	iverilog -g2012 -o $(B)/long.vvp $(RTL) tb/encoder.sv tb/long_message_tb.sv
	vvp -n $(B)/long.vvp > $(B)/long.log
	@cat $(B)/long.log; grep -q '^PASS' $(B)/long.log

summary: $(B)/summary.csv
$(B)/summary.csv: $(TESTS:%=$(B)/%.log)
	@{ echo "test,errors_total,errors_in_scored_window,good_bits,bad_bits"; \
	   for t in $(TESTS); do \
	     w=$$(sed -n 's/^scored_window_errors = \([0-9]*\).*/\1/p' $(B)/$$t.log); \
	     grep '^corrupted_bits' $(B)/$$t.log | tr -d ' \r' | \
	       sed -E "s/corrupted_bits=([0-9]+),OUT:good=([0-9]+),bad=([0-9]+)/$$t,\1,$$w,\2,\3/"; \
	   done; } > $@
	@cat $@

# Waived: module names differ from file names, and rst is used as an
# asynchronous reset in some blocks and a synchronous one in others.
lint:
	verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-SYNCASYNCNET -sv --top-module decoder $(RTL)

# The six RAMs stay as black boxes, as they would map to memory macros.
synth: | $(B)
	yosys -q -l $(B)/synth.log -p "read_verilog -sv $(RTL); hierarchy -check -top decoder; \
	    blackbox mem mem_disp; synth -flatten -top decoder; check -assert; tee -o $(B)/synth_stat.txt stat"
	@cat $(B)/synth_stat.txt

$(B):
	mkdir -p $@

clean:
	rm -rf $(B) xcelium.d INCA_libs .simvision xrun.log xrun.key xrun.history waves.vcd
