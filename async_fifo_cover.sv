module async_fifo_coverage #(
    parameter ADDR_WIDTH = 4,
    parameter FIFO_DEPTH = 16
)(
    input logic wr_clk, wr_rst_n_sync, wr_en, full,
    input logic [ADDR_WIDTH : 0] wr_ptr,
    input logic rd_clk, rd_rst_n_sync, rd_en, empty,
    input logic [ADDR_WIDTH : 0] rd_ptr
);

  // unsynced, but ok for coverage i think
  logic [ADDR_WIDTH : 0] occupancy;
  assign occupancy = wr_ptr - rd_ptr;

  // accept condition
  logic wr_accept;
  assign wr_accept = wr_en && !full;


  // number of writes in a row
  int wr_burst_len;

  always_ff @(posedge wr_clk or negedge wr_rst_n_sync) begin
    if (!wr_rst_n_sync)      wr_burst_len <= 0;
    else if (wr_accept)      wr_burst_len <= wr_burst_len + 1;
    else                     wr_burst_len <= 0;
  end

  // write and read at the same time, unrigorous since unsynced. also statistically improbable.
  logic simultaneous_rw;
  assign simultaneous_rw = wr_accept && (rd_en && !empty);

  covergroup cg_fifo @(posedge wr_clk iff wr_rst_n_sync);
    option.per_instance = 1;

    cp_full: coverpoint full {
      bins hit = {1};
    }

    cp_empty: coverpoint empty {
      bins hit = {1};
    }

    cp_occupancy: coverpoint occupancy {
      bins empty_occ  = {0};
      bins near_empty = {1};
      bins mid_range  = {[2 : FIFO_DEPTH-2]};
      bins near_full  = {FIFO_DEPTH-1};
      bins full_occ   = {FIFO_DEPTH};
    }

    cp_simul_rw: coverpoint simultaneous_rw {
      bins hit = {1};
    }

    cross_full_simul: cross cp_full, cp_simul_rw;

    cp_burst_len: coverpoint wr_burst_len {
      bins none        = {0};
      bins short_burst = {[1:3]};
      bins med_burst   = {[4:8]};
      bins long_burst  = {[9:$]};
    }

  endgroup

  cg_fifo cg = new();

endmodule

bind async_fifo async_fifo_coverage #(.ADDR_WIDTH(ADDR_WIDTH), .FIFO_DEPTH(FIFO_DEPTH)) u_coverage (.*);