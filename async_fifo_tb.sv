module tb_async_fifo;
  localparam DATA_WIDTH = 8;
  localparam FIFO_DEPTH = 16;

  localparam WRITE_HALF_WIDTH = 3;
  localparam READ_HALF_WIDTH  = 20;

  logic wr_clk = 0, rd_clk = 0;
  logic wr_en, wr_rst_n, rd_en, rd_rst_n;
  logic [DATA_WIDTH-1:0] wr_data, rd_data;
  logic full, empty;

  always #WRITE_HALF_WIDTH wr_clk = ~wr_clk;
  always #READ_HALF_WIDTH  rd_clk = ~rd_clk;

  async_fifo #(.DATA_WIDTH(DATA_WIDTH), .FIFO_DEPTH(FIFO_DEPTH)) dut (
    .wr_clk(wr_clk), .wr_en(wr_en), .wr_rst_n(wr_rst_n), .wr_data(wr_data),
    .rd_clk(rd_clk), .rd_en(rd_en), .rd_rst_n(rd_rst_n), .rd_data(rd_data),
    .full(full), .empty(empty)
  );

  // scoreboard
  logic [DATA_WIDTH-1:0] expected_q[$];
  int errors = 0;
  int writes = 0, reads = 0;

  // checks the dut's conditions to stay correctly updated
  always @(posedge wr_clk)
    if (wr_rst_n && wr_en && !full) begin
      expected_q.push_back(wr_data);
      writes++;
    end

  // making sure the read value is right
  logic                  chk_valid;
  logic [DATA_WIDTH-1:0] chk_exp;

  always @(posedge rd_clk) begin
    if (chk_valid) begin
      // $fwrite(obs_fd, "%0d\n", rd_data);
      if (rd_data !== chk_exp) begin
        $display("MiSMaTcH @%0t: expected %0d got %0d", $time, chk_exp, rd_data);
        errors++;
      end
      reads++;
    end

    if (rd_rst_n && rd_en && !empty) begin
      chk_valid <= 1'b1;
      chk_exp   <= expected_q.pop_front();
    end else begin
      chk_valid <= 1'b0;
    end
  end

  // designed to keep trying to write until full flag drops low
  task automatic do_write(input [DATA_WIDTH-1:0] data);
    repeat ($urandom_range(5)) @(posedge wr_clk);
    wr_en   <= 1;
    wr_data <= data;
    @(posedge wr_clk); // need this or the task will run away with old full without letting update, causing mismatch
    while (full) @(posedge wr_clk);   
    wr_en <= 0;
    @(posedge wr_clk); // almost missed this, but necessary. think about race on nba if you tried setting to high after.
  endtask

  // ditto
  task automatic do_read();
    repeat ($urandom_range(5)) @(posedge rd_clk);
    rd_en <= 1;
    @(posedge rd_clk);
    while (empty) @(posedge rd_clk); 
    rd_en <= 0;
    @(posedge rd_clk);
  endtask

  initial begin
    wr_en = 0; rd_en = 0; wr_rst_n = 0; rd_rst_n = 0;
    wr_data = '0;
    repeat (3) @(posedge wr_clk); // hygienic pause
    wr_rst_n = 1; rd_rst_n = 1;

    // fill then empty
    for (int i = 0; i < FIFO_DEPTH; i++) do_write(i); 
    for (int i = 0; i < FIFO_DEPTH; i++) do_read();
    // randomly add 8 and read 8.
    for (int i = 0; i < 8; i++) do_write($urandom_range(255));
    for (int i = 0; i < 8; i++) do_read();

    // simultaneous writes and reads, 1200 stimuli. bane of my existence
    fork
      begin for (int i = 0; i < 1200; i++) do_write($urandom_range(255)); end
      begin for (int i = 0; i < 1200; i++) do_read();                     end
    join

    repeat (4) @(posedge rd_clk);   // pause to settle

    // should have same reads and writes, so q should be empty
    if (expected_q.size() != 0)
      $display("CAREFUL: %0d unread items left in expected_q", expected_q.size());

    // yippee
    if (errors == 0 && writes == reads && writes > 0)
      $display("YAY: %0d writes, %0d reads, 0 mismatches", writes, reads);
    // not yippee
    else
      $display("RIP: errors=%0d writes=%0d reads=%0d leftover=%0d",
               errors, writes, reads, expected_q.size());
    // i don't think this works yet    
    $display("Coverage: %0.2f%%", dut.u_coverage.cg.get_coverage());
    $finish;
  end

  // we're stuck
  initial begin
   #500000;
    $display("SIM STUCK: wr_ptr=%0d rd_ptr=%0d full=%0d empty=%0d writes=%0d reads=%0d",
             dut.wr_ptr, dut.rd_ptr, full, empty, writes, reads);
    $finish;
  end

  /*
  initial begin
    forever begin
      #50000;
      $display("[%0t] heartbeat: writes=%0d reads=%0d wr_ptr=%0d rd_ptr=%0d full=%0d empty=%0d",
                $time, writes, reads, dut.wr_ptr, dut.rd_ptr, full, empty);
    end
  end
  */
endmodule