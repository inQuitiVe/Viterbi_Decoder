// Icarus Verilog only: stands in for xrun's -timescale and -defparam options.
// Must be the first file on the command line.
`timescale 1ns/1ps

`ifdef BURST_LEN
module burst_override;
   defparam viterbi_tx_rx_tb.vtr.BURST_LEN = `BURST_LEN;
endmodule
`endif
