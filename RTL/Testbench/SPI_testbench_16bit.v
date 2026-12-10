`timescale 1ns/1ps

module SPI_testbench;

    // System clock and reset
    reg clk;
    reg reset;

    // SPI configuration
    reg [1:0] mode;
    reg [15:0] divider;
    reg [15:0] byte_count;

    // Master transmit interface
    reg [7:0] master_tx_data;
    reg master_tx_valid;
    wire master_tx_ready;

    // Master receive interface
    wire [7:0] master_rx_data;
    reg master_rx_ready;
    wire master_rx_valid;

    // Master status
    wire master_busy;
    wire master_done;

    // SPI signals
    wire sclk;
    wire mosi;
    wire miso;
    wire cs_n;

    // Slave transmit interface
    reg [15:0] slave_tx_data;
    reg slave_tx_valid;
    wire slave_tx_ready;

    // Slave receive interface
    wire [15:0] slave_rx_data;
    wire slave_rx_valid;
    reg slave_rx_ready;

    // Slave status
    wire tx_underrun;
    wire rx_overrun;
    wire MISO_oe;
    reg start;

    //Receive Data Capture Declaration
    reg [7:0] master_received [0:3];
    reg [15:0] slave_received [0:2];
    reg [2:0] master_rx_count;
    reg [1:0] slave_rx_count;
    reg capture_clear;

    reg master_rx_seen;
    reg slave_rx_seen;

    reg tx_underrun_prev;

    integer error_count;
    integer tests_passed;
    integer tests_failed;
    integer test_error_start;

    //Instantiating SPI Master
    SPI_Master MASTER
    (
        .reset(reset),
        .clk(clk),
        .start(start),
        .byte_count(byte_count),
        .mode(mode),
        .divider(divider),

        .tx_data(master_tx_data),
        .tx_valid(master_tx_valid),
        .tx_ready(master_tx_ready),

        .rx_data(master_rx_data),
        .rx_ready(master_rx_ready),
        .rx_valid(master_rx_valid),

        .busy(master_busy),
        .done(master_done),

        .sclk(sclk),
        .mosi(mosi),
        .cs_n(cs_n),
        .miso(miso)
    );

   //Instantiating SPI Slave
    SPI_Slave #(
        .DATA_WIDTH(16),
        .ADDR_WIDTH(2)
    )
    SLAVE
    (
        .sys_clk(clk),
        .reset(reset),

        .SCLK(sclk),
        .MOSI(mosi),
        .CS_N(cs_n),
        .mode(mode),

        .MISO(miso),
        .MISO_oe(MISO_oe),

        .tx_data(slave_tx_data),
        .tx_valid(slave_tx_valid),
        .tx_ready(slave_tx_ready),

        .rx_data(slave_rx_data),
        .rx_valid(slave_rx_valid),
        .rx_ready(slave_rx_ready),

        .tx_underrun(tx_underrun),
        .rx_overrun(rx_overrun)
    );

    
    // Task: Send 16-bit word to the slave TX FIFO
task slave_send_word;
    input [15:0] data;

    begin
        @(negedge clk);
        slave_tx_data = data;
        slave_tx_valid = 1'b1;

        while (!slave_tx_ready)
            @(negedge clk);

        @(negedge clk);
        slave_tx_valid = 1'b0;
    end
endtask

// Task: Test one 16-bit transfer in a selected SPI mode
task test_16bit_mode;
    input [1:0] test_mode;

    begin
        // Clear previous receive captures
        @(negedge clk);
        capture_clear = 1'b1;

        @(negedge clk);
        capture_clear = 1'b0;

        // Configure the SPI mode
        mode = test_mode;

        // Queue one 16-bit slave TX word
        slave_send_word(16'h3CC3);

        // Start two 8-bit master transfers
        byte_count = 16'd2;
        start_transaction();

        master_send_byte(8'hA5);
        master_send_byte(8'h96);

        // Wait for the transaction to finish
        wait_transaction_done();

        // Wait until the slave has captured its 16-bit word
        wait((master_rx_count == 2) &&
     (slave_rx_count == 1));

        repeat (10) @(posedge clk);

        $display("--------------------------------");
        $display("16-BIT TEST - MODE %0d", test_mode);
        $display("Master received: %h %h",
                 master_received[0], master_received[1]);
        $display("Slave received : %h",
                 slave_received[0]);
        $display("TX underrun    : %b", tx_underrun);
        $display("RX overrun     : %b", rx_overrun);

        if ((master_received[0] == 8'h3C) &&
            (master_received[1] == 8'hC3) &&
            (slave_received[0] == 16'hA596) &&
            (tx_underrun == 1'b0) &&
            (rx_overrun == 1'b0))
            $display("MODE %0d PASSED", test_mode);
        else
            $display("MODE %0d FAILED", test_mode);

        // Let CS return inactive before the next test
        wait(cs_n == 1'b1);
        repeat (5) @(posedge clk);
    end
endtask

// Task: Test 16-bit RX backpressure
task test_16bit_backpressure;
    reg [15:0] held_rx_data;
    integer hold_cycle;

    begin
        $display("--------------------------------");
        $display("16-BIT RX BACKPRESSURE TEST");
        $display("--------------------------------");

        // Clear previous capture counters
        @(negedge clk);
        capture_clear = 1'b1;

        @(negedge clk);
        capture_clear = 1'b0;

        // Stop the RX consumer
        slave_rx_ready = 1'b0;

        // Queue one 16-bit TX word for the slave
        slave_send_word(16'h3CC3);

        // Configure a two-byte master transaction
        mode = 2'b00;
        byte_count = 16'd2;

        start_transaction();

        master_send_byte(8'hA5);
        master_send_byte(8'h96);

        // Wait for the SPI transaction to finish
        wait_transaction_done();

        // Wait for the slave to present its completed word
        wait(slave_rx_valid == 1'b1);

        held_rx_data = slave_rx_data;

        $display("RX data while stalled: %h", held_rx_data);

        // Check that valid and data remain stable
        for (hold_cycle = 0; hold_cycle < 5;
             hold_cycle = hold_cycle + 1)
        begin
            @(posedge clk);

            if ((slave_rx_valid !== 1'b1) ||
                (slave_rx_data !== held_rx_data))
            begin
                $display("BACKPRESSURE CHECK FAILED at cycle %0d",
                         hold_cycle);
                error_count = error_count + 1;
            end
        end

        // Release backpressure
        @(negedge clk);
        slave_rx_ready = 1'b1;

        // Wait for both master bytes and the slave word to be captured
        wait((master_rx_count == 2) &&
             (slave_rx_count == 1));

        #10;

        if ((held_rx_data == 16'hA596) &&
            (slave_received[0] == 16'hA596))
            $display("16-BIT RX BACKPRESSURE PASSED");
        else
        begin
            $display("16-BIT RX BACKPRESSURE FAILED");
            error_count = error_count + 1;
        end

        $display("Captured slave word: %h", slave_received[0]);

        // Ensure the transaction is deselected
        wait(cs_n == 1'b1);
        repeat (5) @(posedge clk);
    end
endtask

    // Task: Send byte from the master
    task master_send_byte;
        input [7:0] data;

        begin
            wait(master_tx_ready);

            @(negedge clk);
            master_tx_data = data;
            master_tx_valid = 1'b1;

            @(posedge clk);
            while (!master_tx_ready)
                @(posedge clk);

            @(negedge clk);
            master_tx_valid = 1'b0;
        end
    endtask

    // Task: Start an SPI transaction
    task start_transaction;
        begin
            @(negedge clk);
            start = 1'b1;

            @(negedge clk);
            start = 1'b0;
        end
    endtask

    // Task: Wait for master transaction completion
    task wait_transaction_done;
        begin
            wait(master_done == 1'b1);
        end
    endtask

    // Task: Wait until expected bytes are captured
    task wait_for_received_bytes;
        input [1:0] expected_count;

        begin
            wait((master_rx_count == expected_count) &&
                 (slave_rx_count == expected_count));
        end
    endtask

    // Task: Check received data from both sides
    task check_received_data;
        input [7:0] m0, m1, m2;
        input [7:0] s0, s1, s2;

        begin
            if ((master_received[0] !== m0) ||
                (master_received[1] !== m1) ||
                (master_received[2] !== m2) ||
                (slave_received[0] !== s0) ||
                (slave_received[1] !== s1) ||
                (slave_received[2] !== s2))
            begin
                $display("DATA CHECK FAILED");
                $display("Master: %h %h %h",
                         master_received[0],
                         master_received[1],
                         master_received[2]);
                $display("Slave : %h %h %h",
                         slave_received[0],
                         slave_received[1],
                         slave_received[2]);

                error_count = error_count + 1;
            end
            else
                $display("DATA CHECK PASSED");
        end
    endtask

    // Task: Check SPI status signals
    task check_status;
        input expected_underrun;
        input expected_overrun;

        begin
            if ((tx_underrun !== expected_underrun) ||
                (rx_overrun !== expected_overrun) ||
                (cs_n !== 1'b1) ||
                (MISO_oe !== 1'b0))
            begin
                $display("STATUS CHECK FAILED");
                $display("TX underrun : %b", tx_underrun);
                $display("RX overrun  : %b", rx_overrun);
                $display("CS_N        : %b", cs_n);
                $display("MISO_oe     : %b", MISO_oe);

                error_count = error_count + 1;
            end
            else
                $display("STATUS CHECK PASSED");
        end
    endtask

    // Task: Clear receive capture counters
    task clear_receive_capture;
        begin
            @(negedge clk);
            capture_clear = 1'b1;

            @(negedge clk);
            capture_clear = 1'b0;
        end
    endtask

    
    // TEST: CS deselect and reselect
    task test_cs_deselect_reselect;
        begin
            $display("TEST: CS DESELECT / RESELECT");

            // Transaction 1: Mode 1
            mode = 2'b01;

            $display("\nTransaction 1 - Mode %b", mode);

            check_status(1'b0, 1'b0);

            // Clear capture counters, not DUT reset
            clear_receive_capture();

            // Transaction 2: Mode 2
            mode = 2'b10;

            $display("\nTransaction 2 - Mode %b", mode);

            check_status(1'b0, 1'b0); 
            clear_receive_capture();

        end
    endtask

    // TEST: All four SPI modes
    task test_all_modes;
        begin
           
            $display("TEST: ALL FOUR SPI MODES");

            // Mode 0
            mode = 2'b00;

            $display("Checking Mode 0");
            
            check_status(1'b0, 1'b0);

            clear_receive_capture();

            // Mode 1
            mode = 2'b01;

            
            $display("Checking Mode 1");
           
            check_status(1'b0, 1'b0);

            clear_receive_capture();

            // Mode 2
            mode = 2'b10;

            
            $display("Checking Mode 2");
            
            check_status(1'b0, 1'b0);

            clear_receive_capture();

            // Mode 3
            mode = 2'b11;

            
            $display("Checking Mode 3");
            
            check_status(1'b0, 1'b0);
            clear_receive_capture();

        end
    endtask

    // TEST: RX BACKPRESSURE
    task test_rx_backpressure;
        reg [7:0] held_rx_data;
        integer hold_cycle;

        begin
            $display("\nTEST: RX BACKPRESSURE");
            

            // Stop the slave's RX consumer
            slave_rx_ready = 1'b0;

            // Send three bytes in both directions
            
            start_transaction();

            
            // Wait until SPI transfer is complete
            wait_transaction_done();

            // Wait for the slave to present received data
            wait(slave_rx_valid == 1'b1);

            held_rx_data = slave_rx_data;

            // Check that valid and data remain stable
            repeat (5)
            begin
                @(posedge clk);

                if ((slave_rx_valid !== 1'b1) ||
                    (slave_rx_data !== held_rx_data))
                begin
                    $display("RX BACKPRESSURE CHECK FAILED");
                    error_count = error_count + 1;
                end
            end

            $display("RX data held stable: %h", held_rx_data);

            // Allow the slave to deliver received bytes
            @(negedge clk);
            slave_rx_ready = 1'b1;

            wait_for_received_bytes(2'd3);

            #10;

            check_received_data(
                8'h3C, 8'hC3, 8'h5A,
                8'hA5, 8'h96, 8'hF0
            );

            check_status(1'b0, 1'b0);

            clear_receive_capture();
        end
    endtask

    // TEST: 16-BIT TX STARVATION
task test_tx_starvation;
    begin
        $display("\n16-BIT TX STARVATION TEST");

        // Clear previous receive captures
        @(negedge clk);
        capture_clear = 1'b1;

        @(negedge clk);
        capture_clear = 1'b0;

        // Queue only one 16-bit word
        slave_send_word(16'h3CC3);

        // Master requests two 16-bit words (four bytes)
        mode = 2'b00;
        byte_count = 16'd4;

        start_transaction();

        // Master transmits four bytes
        master_send_byte(8'hA5);
        master_send_byte(8'h96);
        master_send_byte(8'hF0);
        master_send_byte(8'h5A);

        wait_transaction_done();

        // Wait for four master bytes and two slave words
        wait((master_rx_count == 4) &&
             (slave_rx_count == 2));

        #10;

        // Check master received data
        if ((master_received[0] !== 8'h3C) ||
            (master_received[1] !== 8'hC3) ||
            (master_received[2] !== 8'h00) ||
            (master_received[3] !== 8'h00))
        begin
            $display("MASTER TX STARVATION DATA CHECK FAILED");
            error_count = error_count + 1;
        end
        else
            $display("MASTER RECEIVED: 3C C3 00 00");

        // Check slave received data
        if ((slave_received[0] !== 16'hA596) ||
            (slave_received[1] !== 16'hF05A))
        begin
            $display("SLAVE RX DATA CHECK FAILED");
            error_count = error_count + 1;
        end
        else
            $display("SLAVE RECEIVED: A596 F05A");

        // Underrun expected, overrun not expected
        check_status(1'b1, 1'b0);

        $display("16-BIT TX STARVATION TEST COMPLETED");

        clear_receive_capture();
    end
endtask

    // Record individual test result
    task record_test_result;
        input integer previous_error_count;

        begin
            if (error_count == previous_error_count)
            begin
                tests_passed = tests_passed + 1;
                $display("TEST RESULT: PASSED");
            end
            else
            begin
                tests_failed = tests_failed + 1;
                $display("TEST RESULT: FAILED");
            end
        end
    endtask

    // Clock generation
    initial
    begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // Reset sequence
    initial
    begin

        $dumpfile("SPI_testbench.vcd");
        $dumpvars(0, SPI_testbench);

        reset = 1'b1;

        start = 1'b0;

        capture_clear = 1'b0;
        error_count = 0;
        tests_passed = 0;
        tests_failed = 0;

        mode = 2'b11;
        divider = 16'd5;
        byte_count = 16'd3;

        master_tx_data = 8'hA5;
        master_tx_valid = 1'b0;
        master_rx_ready = 1'b1;

        slave_tx_data = 16'h0000;
        slave_tx_valid = 1'b0;
        slave_rx_ready = 1'b1;

        #30;
        reset = 1'b0;
    end

    // Main test sequence
initial
begin
    wait(reset == 1'b0);

    repeat (5) @(posedge clk);

    test_16bit_mode(2'b00);
    test_16bit_mode(2'b01);
    test_16bit_mode(2'b10);
    test_16bit_mode(2'b11);

    test_16bit_backpressure();
    
    test_tx_starvation();

    $display("--------------------------------");
    $display("16-BIT FOUR-MODE TEST COMPLETED");
    $display("--------------------------------");

    $finish;
end

    //Receive data capture monitor
    always @(posedge clk or posedge reset)
    begin
        if (reset)
        begin
            master_rx_count <= 2'd0;
            slave_rx_count  <= 2'd0;

            master_rx_seen <= 1'b0;
            slave_rx_seen  <= 1'b0;
        end
        else if (capture_clear)
        begin
            master_rx_count <= 2'd0;
            slave_rx_count  <= 2'd0;

            master_rx_seen <= 1'b0;
            slave_rx_seen  <= 1'b0;
        end
        else
        begin
            if (master_rx_valid && (master_rx_count < 4))
            begin
                master_received[master_rx_count] <= master_rx_data;
                master_rx_count <= master_rx_count + 1'b1;
                master_rx_seen <= 1'b1;
            end

            if (slave_rx_valid && slave_rx_ready && (slave_rx_count < 3))
            begin
                slave_received[slave_rx_count] <= slave_rx_data;
                slave_rx_count <= slave_rx_count + 1'b1;
                slave_rx_seen <= 1'b1;
            end
        end
    end

    // Simulation timeout
    initial
    begin
        #100000;

        $display("--------------------------------");
        $display("TEST FAILED: Simulation timeout");
        $display("Master busy     : %b", master_busy);
        $display("Master done     : %b", master_done);
        $display("Master RX seen  : %b", master_rx_seen);
        $display("Slave RX seen   : %b", slave_rx_seen);
        $display("--------------------------------");

        $finish;
    end

    //Underrun Monitor
    always @(posedge clk or posedge reset)
    begin
        if (reset)
            tx_underrun_prev <= 1'b0;
        else
        begin
            if (tx_underrun && !tx_underrun_prev)
                $display("TX UNDERRUN FIRST ASSERTED at time=%0t", $time);

            tx_underrun_prev <= tx_underrun;  
        end
    end

endmodule
