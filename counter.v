module counter_2bit (
    input wire clk,
    input wire reset,
    input wire update_valid,
    input wire actual_taken,

    output wire predicted_taken,
    output reg [1:0] state
);

    // MSB determines prediction
    assign predicted_taken = state[1];

    always @(posedge clk or posedge reset) begin

        if (reset)
            state <= 2'b01;  // Weakly Not Taken

        else if (update_valid) begin

            if (actual_taken && state != 2'b11)
                state <= state + 1'b1;

            else if (!actual_taken && state != 2'b00)
                state <= state - 1'b1;

        end
    end

endmodule