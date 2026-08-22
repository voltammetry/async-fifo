module async_fifo_assertions #(
    parameter ADDR_WIDTH = 4 // placeholder val
)
    (
    input logic wr_clk, wr_rst_n_sync, full, wr_en,
    input logic [ADDR_WIDTH : 0] wr_ptr, wr_ptr_gray,
    input logic rd_clk, rd_rst_n_sync, empty, rd_en,
    input logic [ADDR_WIDTH : 0] rd_ptr, rd_ptr_gray
);
    // don't add when full
    property no_overflow;
        @(posedge wr_clk) disable iff (!wr_rst_n_sync) 
        (wr_en && full) |=> $stable(wr_ptr);
    endproperty
    assert property (no_overflow);

    // don't read when empty
    property no_empty_read;
        @(posedge rd_clk) disable iff (!rd_rst_n_sync)
        (rd_en && empty) |=> $stable(rd_ptr);
    endproperty
    assert property (no_empty_read);

    // gray changes by 1 bit only
    property gray_wr_ptr;
        @(posedge wr_clk) disable iff (!wr_rst_n_sync)
        $onehot0(wr_ptr_gray ^ $past(wr_ptr_gray));
    endproperty
    assert property (gray_wr_ptr);

    // ditto
    property gray_rd_ptr;
        @(posedge rd_clk) disable iff (!rd_rst_n_sync)
        $onehot0(rd_ptr_gray ^ $past(rd_ptr_gray));
    endproperty

    assert property (gray_rd_ptr);

endmodule

bind async_fifo async_fifo_assertions #(.ADDR_WIDTH(ADDR_WIDTH)) u_assertions (.*);

