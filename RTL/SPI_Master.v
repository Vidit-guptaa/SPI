`timescale 1ns / 1ps
module SPI_Master(
input reset,
input clk,
input start,
input [15:0] byte_count,
input [1:0] mode,
input [15:0] divider,

input [7:0] tx_data,
output wire tx_ready,
input tx_valid,

output reg [7:0] rx_data,
input rx_ready,
output reg rx_valid,

output wire busy,
output reg done,

output reg sclk,
output reg mosi,
output reg cs_n,
input miso
    );
    parameter  IDLE=3'd0,
               WAIT_TX=3'd1,
               SETUP=3'd2,
               TRANSFER=3'd3,
               BYTE_WAIT=3'd4,
               FINISH=3'd5;

    reg [2:0] state,next_state;
    
    reg [15:0] divider_reg;
    reg [1:0]  mode_reg;
    reg [15:0] bytes_remaining;

    reg [15:0] divider_count;
    reg [3:0]  edge_count;
    reg [2:0]  bit_count;
    
    reg [7:0] tx_shift;
    reg [7:0] rx_shift;

    wire tx_handshake=tx_valid&&tx_ready;
    wire rx_accept=rx_valid&&rx_ready;
     
    assign busy=(state!=IDLE);
    assign tx_ready=(state==WAIT_TX); 
    
    wire edge_tick;
    wire leading_edge;
    wire sample_event;
    wire shift_event;
    
    //edge_tick is the edge where sclk shouldchange in terms of the divider count cycles.
    assign edge_tick=(state==TRANSFER)&&(divider_count==(divider_reg-16'd1));
    //divider count would be equivalent to the cycle count of the sclk with respect to device clk.
    assign leading_edge=edge_tick&&(sclk==mode_reg[1]);
    //if sclk is in the same state as the polarity, leading edge becomes true
    assign sample_event =edge_tick&&(mode_reg[0]?!leading_edge:leading_edge);
    //Phase decides the edge for sampling.
    assign shift_event=edge_tick&&(!sample_event);
    //the opposite of the sample edge.
    
    // Clock Engine
     always @(posedge clk or posedge reset) begin
        if (reset) begin
            divider_count<=16'd0;
            sclk<=1'b0;
        end
        else begin
            if (state!=TRANSFER) begin
                divider_count<=16'd0;
                sclk<=mode_reg[1];
            end
            else if (edge_tick) begin
                divider_count<=16'd0;
                sclk<=~sclk;
            end
            else begin
                divider_count<=divider_count+1'b1;
            end
        end
    end
    
    //Next-state block
    always@(*) begin
        next_state=state;
        case (state)
        
            IDLE: begin
                if (start&&(byte_count!=16'd0)&&(divider != 16'd0))
                    next_state=WAIT_TX;
            end

            WAIT_TX: begin
                if (tx_handshake)
                    next_state=SETUP;
            end

            SETUP: begin
                next_state=TRANSFER;
            end

            TRANSFER: begin
                if (edge_tick&&(edge_count==4'd15)) begin
                    if (bytes_remaining==16'd1)
                        next_state=FINISH;
                    else
                        next_state=BYTE_WAIT;
                end
            end

            BYTE_WAIT: begin
                if (!rx_valid||rx_ready)
                    next_state=WAIT_TX;
            end

            FINISH: begin
                if (!rx_valid||rx_ready)
                    next_state=IDLE;
            end

            default: begin
                next_state=IDLE;
            end
        endcase
    end
    
    //FSM register variables and updation
    always@(posedge clk or posedge reset) begin
        if (reset) begin
            state<=IDLE;
            bytes_remaining<=16'd0;
            divider_reg<=16'd1;
            mode_reg<=2'b00;
            edge_count<=4'd0;
            cs_n<=1'b1;
            done<=1'b0;
        end
        else begin
            state<=next_state;
            done<=1'b0;

            //Accepting a new transaction.
            if (state==IDLE) begin
                if (start&&(byte_count!=16'd0)&&(divider!=16'd0)) begin
                 $display("START CAPTURE: time=%0t byte_count=%d divider=%d",
                 $time, byte_count, divider);
                    bytes_remaining<=byte_count;
                    divider_reg<=divider;
                    mode_reg<=mode;
                    edge_count<=4'd0;
                end
            end

            //TX byte accepted
            if (tx_handshake) begin
                cs_n<=1'b0;
                edge_count<=4'd0;
            end

            //16 SCLK transitions per byte.
            if ((state==TRANSFER)&&edge_tick) begin
                if (edge_count==4'd15) begin
                    edge_count<=4'd0;
                    bytes_remaining<=bytes_remaining-1'b1;
                end
                else begin
                    edge_count<=edge_count+1'b1;
                end
            end
            
            // FINISH state with cs returning to high and when receiver ready
            if (state==FINISH) begin
                if (!rx_valid||rx_ready) begin
                    cs_n<=1'b1;
                    done<=1'b1;
                end
            end
        end
    end
    
    //TX/RX block
    always@(posedge clk or posedge reset) begin
        if (reset) begin
            tx_shift<=8'd0;
            rx_shift<=8'd0;
            bit_count<=3'd0;
            mosi<=1'b0;
            rx_data<=8'd0;
            rx_valid<=1'b0;
        end
        else begin
        if (tx_handshake) begin
                tx_shift<=tx_data;
                rx_shift<=8'd0;
                bit_count<=3'd0;
                
                if (mode_reg[0]==1'b0)
                    mosi<=tx_data[7];
                else
                    mosi<=1'b0;
            end

            if (shift_event) begin
                if (mode_reg[0]==1'b1)
                    mosi<=tx_shift[7];
                else
                    mosi<=tx_shift[6];

                tx_shift<={tx_shift[6:0], 1'b0};
            end

            if (sample_event) begin
                rx_shift<={rx_shift[6:0], miso};

                if (bit_count==3'd7) begin
                    rx_data<={rx_shift[6:0], miso};
                    rx_valid<=1'b1;
                end

                bit_count<=bit_count+1'b1;
            end

            if (rx_accept)
                rx_valid<=1'b0;
        end
    end

endmodule
