module async_fifo #(
  parameter DATA_WIDTH = 8, // element width
  parameter FIFO_DEPTH = 16 // element count in queue
)(
  input logic wr_clk, wr_en, wr_rst_n, // write clock, write flag, write active low reset
  input logic [DATA_WIDTH - 1 : 0] wr_data, // data to be written to queue.
  input logic rd_clk, rd_en, rd_rst_n, // same as above for read
  output logic [DATA_WIDTH - 1 : 0] rd_data, // same as above for read
  output logic full, // is the queue full
  output logic empty // is the queue empty
);

  localparam ADDR_WIDTH = $clog2(FIFO_DEPTH); // bits needed to cover the fifo length
  logic [DATA_WIDTH - 1 : 0] mem [0 : FIFO_DEPTH - 1]; // queue instantiation with elem width and queue depth specified
  logic [ADDR_WIDTH : 0] wr_ptr; // tracks how much we've written
  logic [ADDR_WIDTH : 0] rd_ptr; // tracks how much we've read
  logic [ADDR_WIDTH : 0] wr_ptr_gray; // gray code ver. same with below.
  logic [ADDR_WIDTH : 0] rd_ptr_gray;
  logic [ADDR_WIDTH : 0] wr_ptr_gray_sync1, wr_ptr_gray_sync2; // synced version for the read clock and empty computation
  logic [ADDR_WIDTH : 0] rd_ptr_gray_sync1, rd_ptr_gray_sync2; // same thing but for full.
  logic wr_rst_sync1, wr_rst_n_sync; // synced resets for deasserts
  logic rd_rst_sync1, rd_rst_n_sync;
  assign wr_ptr_gray = wr_ptr ^ (wr_ptr >> 1); // gray code definition. binary to gray
  assign rd_ptr_gray = rd_ptr ^ (rd_ptr >> 1);

  // synchronized write reset
  always_ff @(posedge wr_clk or negedge wr_rst_n)
  if (!wr_rst_n) begin
    wr_rst_sync1  <= 1'b0;
    wr_rst_n_sync <= 1'b0;
  end else begin
    wr_rst_sync1  <= 1'b1;
    wr_rst_n_sync <= wr_rst_sync1;
  end
  
  // write logic. write to fifo, advance pointer.
  always_ff @(posedge wr_clk or negedge wr_rst_n_sync) begin
    if (!wr_rst_n_sync) begin
      wr_ptr <= '0;
    end else if (wr_en && (!full)) begin 
      mem[wr_ptr[ADDR_WIDTH - 1 : 0]] <= wr_data;
      wr_ptr <= wr_ptr + 1'b1;
    end 
  end
  
  // takes the gray-coded read pointer from 1-2 cycles ago. 
  always_ff @(posedge wr_clk or negedge wr_rst_n_sync) begin
    if (!wr_rst_n_sync) begin
      rd_ptr_gray_sync1 <= '0;
      rd_ptr_gray_sync2 <= '0;
    end else begin
      rd_ptr_gray_sync1 <= rd_ptr_gray;
      rd_ptr_gray_sync2 <= rd_ptr_gray_sync1;
    end
  end
  
  // full computation involves checking equality against the version where first 2 bits are flipped. 
  // remember that the first bit will always be the same for binary and gray, and the rest is trivial
  assign full = (wr_ptr_gray == {~rd_ptr_gray_sync2[ADDR_WIDTH : 
    ADDR_WIDTH - 1], rd_ptr_gray_sync2[ADDR_WIDTH - 2 : 0]});

  // same as above, except note that read data is nba so updates on next cycle. also empty is just equality
  always_ff @(posedge rd_clk or negedge rd_rst_n)
  if (!rd_rst_n) begin
    rd_rst_sync1  <= 1'b0;
    rd_rst_n_sync <= 1'b0;
  end else begin
    rd_rst_sync1  <= 1'b1;
    rd_rst_n_sync <= rd_rst_sync1;
  end
  
  always_ff @(posedge rd_clk or negedge rd_rst_n_sync) begin
    if (!rd_rst_n_sync) begin
      rd_ptr <= '0;
    end else if (rd_en && !empty) begin
      rd_data <= mem[rd_ptr[ADDR_WIDTH - 1 : 0]];
      rd_ptr <= rd_ptr + 1'b1;
    end
  end
  
  always_ff @(posedge rd_clk or negedge rd_rst_n_sync) begin
    if (!rd_rst_n_sync) begin
      wr_ptr_gray_sync1 <= '0;
      wr_ptr_gray_sync2 <= '0;
    end else begin
      wr_ptr_gray_sync1 <= wr_ptr_gray;
      wr_ptr_gray_sync2 <= wr_ptr_gray_sync1;
    end
  end
 
  
  assign empty = (wr_ptr_gray_sync2 == rd_ptr_gray);
endmodule