`timescale 1ns/1ps
module Async_FIFO #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 2
)(
    input reset,

    input wr_clk,
    input wr_en,
    input [DATA_WIDTH-1:0] wr_data,
    output full,

    input rd_clk,
    input rd_en,
    output reg [DATA_WIDTH-1:0] rd_data,
    output empty
);

    localparam DEPTH = (1 << ADDR_WIDTH);
    localparam PTR_WIDTH = ADDR_WIDTH + 1;

    // FIFO memory
    reg [DATA_WIDTH-1:0] memory [0:DEPTH-1];

    // Binary pointers
    reg [PTR_WIDTH-1:0] wr_ptr;
    reg [PTR_WIDTH-1:0] rd_ptr;

    // Gray-coded pointers
    wire [PTR_WIDTH-1:0] wr_gray;
    wire [PTR_WIDTH-1:0] rd_gray;

    // Next binary and Gray pointers
    wire [PTR_WIDTH-1:0] wr_ptr_next;
    wire [PTR_WIDTH-1:0] rd_ptr_next;

    wire [PTR_WIDTH-1:0] wr_gray_next;
    wire [PTR_WIDTH-1:0] rd_gray_next;

    // Synchronized Gray pointers
    reg [PTR_WIDTH-1:0] wr_gray_sync1;
    reg [PTR_WIDTH-1:0] wr_gray_sync2;

    reg [PTR_WIDTH-1:0] rd_gray_sync1;
    reg [PTR_WIDTH-1:0] rd_gray_sync2;

    // Full and empty flags
    reg full_reg;
    reg empty_reg;

    wire full_next;
    wire empty_next;

    assign full = full_reg;
    assign empty = empty_reg;

    // Binary-to-Gray conversion
    assign wr_gray = wr_ptr ^ (wr_ptr >> 1);
    assign rd_gray = rd_ptr ^ (rd_ptr >> 1);

    // Next pointer calculations
    assign wr_ptr_next = wr_ptr + (wr_en && !full);
    assign rd_ptr_next = rd_ptr + (rd_en && !empty);

    // Next Gray pointers
    assign wr_gray_next = wr_ptr_next ^ (wr_ptr_next >> 1);
    assign rd_gray_next = rd_ptr_next ^ (rd_ptr_next >> 1);

    // Synchronize write pointer into read domain
    always @(posedge rd_clk or posedge reset) begin
        if (reset) begin
            wr_gray_sync1 <= 0;
            wr_gray_sync2 <= 0;
        end
        else begin
            wr_gray_sync1 <= wr_gray;
            wr_gray_sync2 <= wr_gray_sync1;
        end
    end

    // Synchronize read pointer into write domain
    always @(posedge wr_clk or posedge reset) begin
        if (reset) begin
            rd_gray_sync1 <= 0;
            rd_gray_sync2 <= 0;
        end
        else begin
            rd_gray_sync1 <= rd_gray;
            rd_gray_sync2 <= rd_gray_sync1;
        end
    end

    // Empty detection
    assign empty_next = (rd_gray_next == wr_gray_sync2);

    always @(posedge rd_clk or posedge reset) begin
        if (reset)
            empty_reg <= 1'b1;
        else
            empty_reg <= empty_next;
    end

    // Full detection
    assign full_next = (wr_gray_next ==
                       {~rd_gray_sync2[PTR_WIDTH-1:PTR_WIDTH-2],
                          rd_gray_sync2[PTR_WIDTH-3:0]});

    always @(posedge wr_clk or posedge reset) begin
        if (reset)
            full_reg <= 1'b0;
        else
            full_reg <= full_next;
    end

    // Write pointer update
    always @(posedge wr_clk or posedge reset) begin
        if (reset)
            wr_ptr <= 0;
        else if (wr_en && !full)
            wr_ptr <= wr_ptr + 1'b1;
    end

    // Read pointer update
    always @(posedge rd_clk or posedge reset) begin
        if (reset)
            rd_ptr <= 0;
        else if (rd_en && !empty)
            rd_ptr <= rd_ptr + 1'b1;
    end

    // Memory write
    always @(posedge wr_clk) begin
        if (wr_en && !full)
            memory[wr_ptr[ADDR_WIDTH-1:0]] <= wr_data;
    end

    // Memory read
    always @(posedge rd_clk or posedge reset) begin
        if (reset)
            rd_data <= 0;
        else if (rd_en && !empty)
            rd_data <= memory[rd_ptr[ADDR_WIDTH-1:0]];
    end

endmodule
