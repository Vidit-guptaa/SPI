`timescale 1ns / 1ps
module SPI_Master_tb(
    );
    reg reset;
    reg clk;
    reg start;

    reg [15:0] byte_count;
    reg [1:0] mode;
    reg [15:0] divider;

    reg [7:0] tx_data;
    wire tx_ready;
    reg tx_valid;

    wire [7:0] rx_data;
    reg rx_ready;
    wire rx_valid;

    wire busy;
    wire done;

    wire sclk;
    wire mosi;
    wire cs_n;
    reg miso;
    reg [39:0] slave_stream;
    integer slave_bit_index;
    reg [7:0] received [0:4];
    integer rx_index;

    
    SPI_Master uut (
        .reset(reset),
        .clk(clk),
        .start(start),
        .byte_count(byte_count),
        .mode(mode),
        .divider(divider),

        .tx_data(tx_data),
        .tx_ready(tx_ready),
        .tx_valid(tx_valid),

        .rx_data(rx_data),
        .rx_ready(rx_ready),
        .rx_valid(rx_valid),

        .busy(busy),
        .done(done),

        .sclk(sclk),
        .mosi(mosi),
        .cs_n(cs_n),
        .miso(miso)
    );
    
    // Clock generation
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end
    
    // Reset and Input Initialization
    initial begin

        reset      = 1'b1;
        start      = 1'b0;

        byte_count = 16'd1;
        mode       = 2'b01;
        divider    = 16'h5;

        tx_data    = 8'hA5;
        tx_valid   = 1'b0;

        rx_ready   = 1'b1;
        rx_index   = 0;
        received[0]= 1'b0;
        received[1]= 1'b0;
        received[2]= 1'b0;
        received[3]= 1'b0;
        received[4]= 1'b0;
        #20;
        reset = 1'b0;

    end
    

// Task to start an SPI transaction
task start_transaction;
    begin

        @(negedge clk);
        start = 1'b1;

        @(negedge clk);
        start = 1'b0;

    end
endtask

// Task to send one byte to the SPI master
task send_byte;
    input [7:0] data;
    begin

        // Wait until the master is ready.
        wait(tx_ready == 1'b1);

        // Present the byte and assert valid.
        @(negedge clk);
        tx_data  = data;
        tx_valid = 1'b1;

        // Deassert valid after the handshake.
        @(negedge clk);
        tx_valid = 1'b0;

    end
endtask

// Task to wait for transaction completion
task wait_transaction_done;
    begin

        wait(done == 1'b1);
        wait(busy == 1'b0);

    end
endtask

// Test: Single-byte SPI
task test_single_byte;
    begin

        // Configure the transaction.
        byte_count = 16'd1;
        mode       = 2'b01;
        divider    = 16'd5;
        rx_ready   = 1'b1;

        // Reset the RX collector for this test.
        rx_index = 0;

        // Start transaction and send data.
        start_transaction();
        send_byte(8'hA5);

        // Wait for completion.
        wait_transaction_done();

        // Allow RX collector to update.
        #1;

        // Check the received byte.
        $display("\n================================");
        $display("      SINGLE-BYTE TEST");
        $display("================================");

        $display("Expected RX : 3C");
        $display("Actual RX   : %h", received[0]);

        if ((rx_index == 1) &&
            (received[0] == 8'h3C) &&
            (cs_n == 1'b1) &&
            (busy == 1'b0)) begin

            $display("SINGLE-BYTE TEST PASSED");

        end
        else begin

            $display("SINGLE-BYTE TEST FAILED");

        end

        $display("================================\n");

    end
endtask

// Test: All four SPI modes
task test_all_modes;
    integer i;
    begin

        $display("\n================================");
        $display("       ALL SPI MODES TEST");
        $display("================================");

        for (i = 0; i < 4; i = i + 1) begin

            byte_count = 16'd1;
            mode       = i;
            divider    = 16'd5;
            rx_ready   = 1'b1;
            rx_index   = 0;

            start_transaction();
            send_byte(8'hA5);
            wait_transaction_done();

            #1;

            $display("Mode %0d: Expected=3C, Actual=%h",
                     i, received[0]);

            if ((rx_index == 1) &&
                (received[0] == 8'h3C) &&
                (cs_n == 1'b1) &&
                (busy == 1'b0))
                $display("Mode %0d PASSED", i);
            else
                $display("Mode %0d FAILED", i);

            // Allow a clock cycle before the next transaction.
            @(negedge clk);

        end

        $display("================================\n");

    end
endtask

// Test: Five-byte SPI transaction
task test_multiple_bytes;
    begin

        // Configure the transaction.
        byte_count = 16'd5;
        mode       = 2'b00;       // SPI Mode 0
        divider    = 16'd5;
        rx_ready   = 1'b1;

        // Restore the slave response stream.
        slave_stream = {
            8'h3C, 8'h96, 8'h5A, 8'hA5, 8'h0F
        };

        // Clear RX collector.
        rx_index = 0;
        received[0] = 0;
        received[1] = 0;
        received[2] = 0;
        received[3] = 0;
        received[4] = 0;

        // Start the five-byte transaction.
        start_transaction();

        // Transmit five bytes.
        send_byte(8'hA5);

        //Byte 2 with TX gap
        wait(tx_ready == 1'b1);

        // Introduce TX gap
        $display("TX GAP STARTED at %0t", $time);

        repeat(20) @(negedge clk);

        $display("TX GAP ENDED at %0t", $time);

        @(negedge clk);
        tx_data  = 8'hC3;
        tx_valid = 1'b1;

        @(posedge clk);

        @(negedge clk);
        tx_valid = 1'b0;

        send_byte(8'h5A);
        send_byte(8'h96);
        send_byte(8'hF0);

        // Wait for transaction completion.
        wait_transaction_done();

        #1;

        // Display results.
        $display("\n================================");
        $display("    MULTIPLE-BYTE TEST");
        $display("================================");

        $display("Expected RX : 3C 96 5A A5 0F");
        $display("Actual RX   : %h %h %h %h %h",
                 received[0], received[1], received[2],
                 received[3], received[4]);

        if ((rx_index == 5) &&
            (received[0] == 8'h3C) &&
            (received[1] == 8'h96) &&
            (received[2] == 8'h5A) &&
            (received[3] == 8'hA5) &&
            (received[4] == 8'h0F) &&
            (cs_n == 1'b1) &&
            (busy == 1'b0)) begin

            $display("\nMULTIPLE-BYTE TEST PASSED");

        end
        else begin

            $display("\nMULTIPLE-BYTE TEST FAILED");
            $display("RX count = %0d", rx_index);

        end

        $display("================================\n");

    end
endtask

//Test: Invalid Byte count
task test_invalid_byte_count; 
    begin

    byte_count = 16'd0;
    mode = 2'b00;
    divider = 16'd5;

    start_transaction();

    repeat(5) @(negedge clk);

    $display("\n================================");
    $display("   INVALID BYTE COUNT TEST");
    $display("================================");

    $display("State           = %b", uut.state);
    $display("CS_N            = %b", cs_n);
    $display("BUSY            = %b", busy);
    $display("DONE            = %b", done);
    $display("BYTES_REMAINING = %d", uut.bytes_remaining);

    if (uut.state == uut.IDLE &&
        cs_n == 1 &&
        busy == 0 &&
        done == 0 &&
        uut.bytes_remaining == 0)
        $display("INVALID BYTE COUNT TEST PASSED");
    else
        $display("INVALID BYTE COUNT TEST FAILED");

    $display("================================");

    end
endtask

//Test: Invalid Divider value
task test_invalid_divider;
    begin

    byte_count = 16'd1;
    mode = 2'b00;
    divider = 16'd0;

    start_transaction();

    repeat(5) @(negedge clk);

    $display("\n================================");
    $display("     INVALID DIVIDER TEST");
    $display("================================");

    $display("State           = %b", uut.state);
    $display("CS_N            = %b", cs_n);
    $display("BUSY            = %b", busy);
    $display("DONE            = %b", done);
    $display("BYTES_REMAINING = %d", uut.bytes_remaining);

    if (uut.state == uut.IDLE &&
        cs_n == 1 &&
        busy == 0 &&
        done == 0 &&
        uut.bytes_remaining == 0)
        $display("INVALID DIVIDER TEST PASSED");
    else
        $display("INVALID DIVIDER TEST FAILED");

    $display("================================");

    end
endtask

//Test: Different divider values	
task test_divider_sweep;
    integer i;
    begin

        byte_count = 16'd1;
        mode       = 2'b01;
        rx_ready   = 1'b1;

        $display("\n================================");
        $display("       DIVIDER SWEEP TEST");
        $display("================================");

        for (i = 0; i < 4; i = i + 1) begin

            case (i)
                0: divider = 16'd1;
                1: divider = 16'd2;
                2: divider = 16'd5;
                3: divider = 16'd10;
            endcase

            rx_index = 0;

            start_transaction();
            send_byte(8'hA5);
            wait_transaction_done();

            #1;

            $display("Divider = %0d | RX = %h", divider, received[0]);

            if ((rx_index == 1) &&
                (received[0] == 8'h3C) &&
                (cs_n == 1'b1) &&
                (busy == 1'b0))
                $display("DIVIDER %0d PASSED", divider);
            else
                $display("DIVIDER %0d FAILED", divider);

        end

        $display("================================\n");

    end
endtask

//Test: Simultaneous transaction task
task test_back_to_back; 
    begin 

    byte_count = 16'd1;
    mode       = 2'b01;
    divider    = 16'd5;
    rx_ready   = 1'b1;
    // Reset RX collector for this test.
    rx_index = 0;
    received[0] = 0;
    received[1] = 0;
    received[2] = 0;
    received[3] = 0;
    received[4] = 0;
    wait(reset == 0);

    start_transaction();    
    send_byte(8'hA5);
    wait_transaction_done();

    $display("Transaction 1 completed at %0t", $time);

    // Change the slave response for transaction 2.
    slave_stream = {8'h96, 8'h5A, 8'hA5, 8'h0F, 8'h00};

    $display("Slave stream changed to: %h", slave_stream);
    //Transaction 2
    start_transaction();
    send_byte(8'hC3);
    wait_transaction_done();    
    $display("Transaction 2 completed at %0t", $time);
    #1;

    $display("\n================================");
    $display(" BACK-TO-BACK TRANSACTION TEST");
    $display("================================");

    $display("Expected RX : 3C 96");
    $display("Actual RX   : %h %h",
             received[0], received[1]);

    if ((rx_index == 2) &&
        (received[0] == 8'h3C) &&
        (received[1] == 8'h96) &&
        (cs_n == 1'b1) &&
        (busy == 1'b0)) begin

        $display("\nBACK-TO-BACK TEST PASSED");

    end
    else begin

        $display("\nBACK-TO-BACK TEST FAILED");

    end

    $display("================================\n");    
end
endtask

// Test: RX backpressure
task test_rx_backpressure;
    reg [7:0] held_rx_data;
    begin

        // Configure a two-byte transaction.
        byte_count = 16'd2;
        mode       = 2'b00;
        divider    = 16'd5;
        rx_ready   = 1'b1;

        rx_index = 0;

        start_transaction();

        // Send both bytes.
        send_byte(8'hA5);
        send_byte(8'hC3);

        // Wait for the first received byte to be accepted.
        wait(rx_index == 1);

        // Refuse the next received byte.
        @(negedge clk);
        rx_ready = 1'b0;

        // Wait until the second byte is presented.
        wait(rx_valid == 1'b1);
        held_rx_data = rx_data;

        $display("\nRX BACKPRESSURE STARTED at %0t", $time);

        // Keep the receiver unavailable for 20 clocks.
        repeat(20) @(negedge clk);

        // Verify that the data remains valid and stable.
        $display("Backpressure check:");
        $display("rx_valid      = %b", rx_valid);
        $display("rx_data       = %h", rx_data);
        $display("held_rx_data  = %h", held_rx_data);
        $display("cs_n          = %b", cs_n);
        $display("busy          = %b", busy);
        if ((rx_valid == 1'b1) && (rx_data == held_rx_data) &&
            (cs_n == 1'b0) && (busy == 1'b1))
            $display("RX BACKPRESSURE HOLD PASSED");
        else
            $display("RX BACKPRESSURE HOLD FAILED");

        // Allow the master to deliver the byte.
        rx_ready = 1'b1;

        wait_transaction_done();
        #1;

        $display("RX BACKPRESSURE RELEASED at %0t", $time);

        if ((rx_index == 2) &&
            (received[0] == 8'h3C) &&
            (received[1] == 8'h96) &&
            (cs_n == 1'b1) &&
            (busy == 1'b0))
            $display("RX BACKPRESSURE TEST PASSED");
        else
            $display("RX BACKPRESSURE TEST FAILED");

        $display("================================\n");

    end
endtask

//Test: Reset and Recover to original state.
task test_reset_recovery;
    begin
        // Test reset during an active transfer.
        byte_count = 16'd2;
        mode       = 2'b00;
        divider    = 16'd5;
        rx_ready   = 1'b1;
        rx_index   = 0;

        start_transaction();
        send_byte(8'hA5);

        wait(uut.state == uut.TRANSFER);
        wait(uut.edge_count == 4'd8);

        #2;
        reset = 1'b1;

        #1;

        $display("\nRESET TEST RESULTS");
        $display("State           = %b", uut.state);
        $display("CS_N            = %b", cs_n);
        $display("SCLK            = %b", sclk);
        $display("BUSY            = %b", busy);
        $display("DONE            = %b", done);
        $display("RX_VALID        = %b", rx_valid);
        $display("EDGE_COUNT      = %d", uut.edge_count);
        $display("BYTES_REMAINING = %d", uut.bytes_remaining);

        if ((uut.state == uut.IDLE) &&
            (cs_n == 1'b1) &&
            (busy == 1'b0) &&
            (done == 1'b0) &&
            (rx_valid == 1'b0) &&
            (sclk == 1'b0) &&
            (uut.edge_count == 4'd0) &&
            (uut.bytes_remaining == 16'd0))
            $display("RESET TEST PASSED");
        else
            $display("RESET TEST FAILED");

        // Test recovery after reset.
        @(negedge clk);
        reset = 1'b0;

        repeat(2) @(negedge clk);

        byte_count = 16'd1;
        rx_index = 0;

        start_transaction();
        send_byte(8'hC3);
        wait_transaction_done();

        #1;

        $display("Recovery RX data = %h", received[0]);

        if ((rx_index == 1) &&
            (received[0] == 8'h3C) &&
            (cs_n == 1'b1) &&
            (busy == 1'b0))
            $display("RECOVERY TEST PASSED");
        else
            $display("RECOVERY TEST FAILED");

        $display("================================\n");
    end
endtask

//Main Sequence
initial begin

    wait(reset == 0);
    test_all_modes();
    test_single_byte();
    test_back_to_back();
    test_multiple_bytes();
    test_invalid_byte_count();
    test_invalid_divider();
    test_divider_sweep();
    test_rx_backpressure();
    test_reset_recovery();
    $finish;

end

// MISO response final
initial begin

    slave_stream = {8'h3C, 8'h96, 8'h5A, 8'hA5, 8'h0F};
    miso=1'b0;
    forever begin

        // Wait for master to select the slave.
        wait(cs_n == 1'b0);
        begin : slave_transfer

            // CPHA = 0
            if(mode[0] == 1'b0) begin

                // Preload first bit.
                miso = slave_stream[39];

                for(slave_bit_index = 38;
                    slave_bit_index >= 0;
                    slave_bit_index = slave_bit_index - 1) begin

                    if(mode[1] == 1'b0)
                        @(negedge sclk or posedge cs_n);
                    else
                        @(posedge sclk or posedge cs_n);

                    if(cs_n == 1'b1)
                        disable slave_transfer;

                    miso = slave_stream[slave_bit_index];

                end

            end

            // CPHA = 1
            else begin

                for(slave_bit_index = 39;
                    slave_bit_index >= 0;
                    slave_bit_index = slave_bit_index - 1) begin

                    if(mode[1] == 1'b0)
                        @(posedge sclk or posedge cs_n);
                    else
                        @(negedge sclk or posedge cs_n);

                    if(cs_n == 1'b1)
                        disable slave_transfer;

                    miso = slave_stream[slave_bit_index];

                end

            end

        end

        wait(cs_n == 1'b1); 
        miso = 1'b0;

    end

end

//RX Receiver    
always @(posedge clk) begin
    if (rx_valid && rx_ready) begin
            received[rx_index] = rx_data;

            $display("Received byte %0d = %h",
                     rx_index + 1, rx_data);

            rx_index = rx_index + 1;
    end
end

// Simulation timeout
    initial begin
        #100000;
        $display("\nERROR: Simulation Timed Out!");
        $finish;
    end
    
    initial begin
    $dumpfile("SPI_Master.vcd");
    $dumpvars(0, SPI_Master_tb);
end
    
    
endmodule
