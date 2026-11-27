module tb_counter;

    reg clk;
    reg reset;
    reg update_valid;
    reg actual_taken;

    wire predicted_taken;
    wire [1:0] state;

    counter_2bit dut (
        .clk(clk),
        .reset(reset),
        .update_valid(update_valid),
        .actual_taken(actual_taken),
        .predicted_taken(predicted_taken),
        .state(state)
    );

    // Clock generation
    always #5 clk = ~clk;

    // Apply one branch outcome
    task train;
        input outcome;
        begin
            @(negedge clk);

            update_valid = 0;
            actual_taken = outcome;

            #1;

            $display(
                "Actual=%b Predicted=%b State=%b",
                actual_taken,
                predicted_taken,
                state
            );

            update_valid = 1;

            @(posedge clk);
            #1;
        end
    endtask

    initial begin

        clk = 0;
        reset = 1;
        update_valid = 0;
        actual_taken = 0;

        // Generate waveform
        $dumpfile("simulation.vcd");
        $dumpvars(0, tb_counter);

        #12;
        reset = 0;

        // Train the predictor
        train(1);
        train(1);
        train(1);
        train(0);
        train(0);

        @(negedge clk);
        update_valid = 0;

        #10;
        $finish;

    end

endmodule