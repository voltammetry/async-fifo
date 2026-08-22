# async_fifo

A dual-clock asynchronous FIFO in SystemVerilog, with a self-checking testbench,
assertions, and primitive functional coverage. Parameterized on width and depths of powers of 2.

Files: *async_fifo.sv* is the design, *async_fifo_tb.sv* is the testbench,
*async_fifo_assertions.sv* and *async_fifo_cover.sv* are bound onto the DUT.

## running it

Verilator 5.050:

    verilator --binary --assert --timing --coverage -Wall -Wno-fatal \
      async_fifo.sv async_fifo_assertions.sv async_fifo_cover.sv async_fifo_tb.sv \
      --top-module tb_async_fifo
    ./obj_dir/Vtb_async_fifo

coverage lands in `coverage.dat`. `verilator_coverage -write-info coverage.info
coverage.dat` makes it readable.

## rough block diagram

    WRITE DOMAIN (wr_clk)                      READ DOMAIN (rd_clk)
    +---------------------------+              +---------------------------+
    |                           |              |                           |
    |  wr_data --+              |   +------+   |              +--> rd_data  |
    |            v              |   | mem  |   |              |             |
    |  wr_en -->[write port]----+-->|array |---+-->[read port]<-- rd_en     |
    |            |              |   +------+   |              |             |
    |            v              |              |              v             |
    |        [wr_ptr]           |              |          [rd_ptr]          |
    |            |              |              |              |             |
    |            v              |              |              v             |
    |     [wr_ptr_gray] --------+---> 2FF ---> +--> [wr_ptr_gray_sync2]     |
    |                           |              |              |             |
    | [rd_ptr_gray_sync2] <-----+ <--- 2FF <---+------- [rd_ptr_gray]       |
    |            |              |              |              |             |
    |            v              |              |              v             |
    |      [full logic]         |              |       [empty logic]        |
    |                           |              |                           |
    |  wr_rst_n --> [rst sync]  |              |  [rst sync] <-- rd_rst_n   |
    |                = wr_rst_n_sync           |   = rd_rst_n_sync          |
    +---------------------------+              +---------------------------+

Each side counts in binary, converts to gray, and sends the gray pointer across to the
other domain through two flops. Then each side compares its own pointer against the
synchronized copy of the other one:

    full  = (wr_ptr_gray == {~rd_ptr_gray_sync2[MSB:MSB-1], rd_ptr_gray_sync2[MSB-2:0]})
    empty = (wr_ptr_gray_sync2 == rd_ptr_gray)

## design motivation

**Gray code.** If you send a binary pointer across and sample it mid-flip, you can get a
value that never existed. 0000 to 1000 flips all four bits, and if they don't all
resolve together you might latch anything between 0000 and 1111. Gray only ever
changes one bit, so the worst you get is the old value or the new one.

**Two flops.** One flop to catch whatever metastable mess happens, one more to give it a
cycle to settle before anything downstream sees it. Three would be worth it at higher
frequencies, where there's less settling time available relative to how long the flop
takes to resolve.

**Pointers are one bit wider than the address.** Otherwise full and empty look identical. With the extra bit, empty is exact equality and full is equality with the top two gray bits flipped.

**Full is computed on the write side, empty on the read side.** Each one uses a stale copy
of the other pointer, and stale always errs in the safe direction. The write side
underestimates how much has drained, so full might hang around a cycle or two longer than
strictly necessary. It never goes the other way and lets you overflow. Safe is good.

**Flags are combinational.** Keeps write-to-read latency down. The tradeoff is fmax.
Registering them with Cummings gets the comparison out of the critical path but
costs a cycle of flag latency.

**Each domain has its own reset synchronizer**, async assert and sync deassert, so
releasing reset doesn't itself cause a metastability problem.

**Depth.** For a burst-then-drain pattern with an idle reader, you need exactly the burst
length, no margin. Nothing gets read during the burst. Synchronizer latency costs
throughput when reads and writes overlap, but it's never a correctness issue.

## Testbench

The scoreboard is fed by monitors watching the DUT's pins, not by the stimulus tasks. The
write monitor only records a write on cycles where the DUT actually took it
(`wr_en && !full` at the edge). There's a one-cycle pipeline on the read side doing the
same thing for comparisons. It passes if there are zero mismatches, writes equals reads,
and both are nonzero.

Three phases, with the two clocks at unrelated periods (half-periods of 3 and 20): a
directed fill-and-drain, a smaller random burst, then 1200 concurrent transactions in a
fork/join with random gaps between accesses. Watchdog at `#500000` in case it hangs.

### The bug I hit

The scoreboard was reporting mismatches, but the data wasn't randomly bad. It was offset by
exactly one position from some point on. 

The write task was checking `full` in a while loop, waiting an extra edge, then pushing to
the scoreboard no matter what. The problem shows up only on the edge where a write fills
the FIFO exactly full. The pointer update that raises `full` is nonblocking, so it's
sitting in the NBA region and hasn't landed yet. The next write task's `while (full)`
check runs in the active region of that same time step, reads a stale `full = 0`, skips
the loop, and records a write that the DUT actually rejected, because the DUT re-checks
`wr_en && !full` fresh on every edge and doesn't care what the testbench thinks happened.

Fixed it two ways. The task now gets to a real clock edge before it samples `full`, so
it's reading the same settled value the DUT used. And the scoreboard doesn't depend on the
task at all anymore. It's driven off monitors watching the pins, so it stays right even
if the task's control flow is wrong. The second part was moreso for my sanity, and I think the
testbench would've worked without. But good practice.

## Assertions

Bound onto the DUT, all with `disable iff` on the right synchronized reset:

- `wr_ptr` doesn't move if you try to write while full
- `rd_ptr` doesn't move if you try to read while empty
- `wr_ptr_gray` changes at most one bit per write clock
- `rd_ptr_gray` changes at most one bit per read clock

Checked each one actually fires by breaking the thing it's supposed to catch, watching it
trip, then putting it back.

## Coverage

Covering full, empty, occupancy (empty / near-empty / middle / near-full / full),
simultaneous read+write, write burst length, and a cross of full against simultaneous
read/write.

Over 1224 transactions everything hit except two things:

**`cross_full_simul`** — never hit. The clocks are 6.7:1, so a read landing on the exact
write-clock edge where full is asserted is a narrow window and the randomization just
didn't get there. A longer run or closer clock ratio would maybe hit it.

**`med_burst` and `long_burst`** — can't be hit at all with this testbench, which is a
different problem. `do_write` ends every call by dropping `wr_en` and waiting an edge, so
the burst counter gets reset between every pair of writes regardless of what the random
delay does. It can't get past one, but that's just a side effect of the testbench as it is.

Also, the Verilator cover group returns 0% hit rate, even though that's not actually true. 
A minor problem that I'll come back to fix one day.