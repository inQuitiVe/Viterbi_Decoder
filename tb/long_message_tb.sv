// Decodes long random messages over an error-free channel and checks every bit.
// viterbi_tx_rx_tb scores 256 bits; this test also crosses block boundaries.
`timescale 1ns/1ps
module long_message_tb;
   localparam int MESSAGES = 20;
   localparam int BITS     = 8 * 1024;
   localparam int LATENCY  = 4104;      // cycles from message bit to decoded bit

   bit         clk;
   logic       rst, enable, message_bit;
   wire        encoder_valid, decoded_bit;
   wire  [1:0] symbol;
   logic [1:0] symbol_q;
   logic       decoder_enable;

   bit         message [BITS];
   int         seed, wrong, total_wrong;

   encoder enc (.clk, .rst, .enable_i(enable), .d_in(message_bit),
                .valid_o(encoder_valid), .d_out(symbol));
   decoder dec (.clk, .rst, .enable(decoder_enable), .d_in(symbol_q),
                .d_out(decoded_bit));

   always #5 clk = ~clk;

   // same channel register as channel/viterbi_tx_rx_clean.sv
   always @(posedge clk) begin
      decoder_enable <= rst ? encoder_valid : 1'b0;
      symbol_q       <= symbol;
   end

   initial begin
      seed = 1;
      for (int m = 0; m < MESSAGES; m++) begin
         rst = 1'b1;  enable = 1'b0;  message_bit = 1'b0;
         @(negedge clk) rst = 1'b0;
         repeat (5) @(negedge clk);
         rst = 1'b1;  enable = 1'b1;
         wrong = 0;
         for (int n = 0; n < BITS + LATENCY; n++) begin
            message_bit = (n < BITS) ? $urandom(seed) : 1'b0;
            if (n < BITS) message[n] = message_bit;
            @(negedge clk);
            if (n >= LATENCY && decoded_bit !== message[n - LATENCY]) begin
               if (wrong == 0)
                  $display("message %0d: first wrong bit at %0d", m, n - LATENCY);
               wrong++;
            end
         end
         total_wrong += wrong;
      end
      $display("long messages: %0d wrong of %0d bits", total_wrong, MESSAGES * BITS);
      $display("%s", total_wrong == 0 ? "PASS" : "FAIL");
      $finish;
   end
endmodule
