`timescale 1ns/1ps
module stress_tb;
    reg clk=0,reset=1,tick=0;
    reg [3:0] buttons=0,aim=0;
    reg [2:0] choice=0;
    reg fire=0,weapon=0;
    wire [2:0] mode,hearts;
    wire [9:0] px,py;
    always #5 clk=~clk;
    riot_core dut(.clk(clk),.reset(reset),.return_to_lobby(1'b0),.frame_tick(tick),.buttons(buttons),
        .aim(aim),.choice(choice),.fire(fire),.pause_press(1'b0),.confirm_press(1'b0),.spread(1'b0),
        .weapon_select(weapon),.player_x(px),.player_y(py),.hearts(hearts),.mode(mode));
    integer n,t,cycles,peak=0,upgrades=0,boss_frames=0;
    reg [31:0] rng=32'h574fa912;
    task frame;
        begin
            tick=1; @(negedge clk); tick=0;
            cycles=1;
            while(dut.step!==0 && cycles<384) begin @(negedge clk); cycles=cycles+1; end
            if (cycles>peak) peak=cycles;
            if (cycles>=384 || ^{mode,hearts,px,py}===1'bx) $fatal(1,"Frame did not settle");
            if (px<16 || px>623 || py<16 || py>431 || hearts>5) $fatal(1,"Player bounds");
            if (dut.boss_active) boss_frames=boss_frames+1;
        end
    endtask
    initial begin
        for (n=0;n<4;n=n+1) begin
            reset=1; repeat (5) @(negedge clk); reset=0;
            choice=n[0] ? 2 : 1; weapon=n[1]; fire=0; frame();
            choice=0; weapon=0; fire=1; frame();
            for(t=0;t<4400 && (mode==1 || mode==4);t=t+1) begin
                rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
                if(mode==4) begin
                    choice=1; upgrades=upgrades+1;
                end else choice=0;
                if(t%32==0) begin buttons=rng[3:0]; aim=rng[7:4]; end
                // Keep the player alive to exercise every late wave and the timeout.
                dut.grace=2;
                frame();
                if(dut.shotgun_selected!==n[1] || dut.second_stage!==n[0]) $fatal(1,"Changed loadout");
            end
            if (mode!=2 && mode!=3) $fatal(1,"Did not end by frame 4400");
            $display("stage %d shotgun %d ended on frame %0d",n[0],n[1],t);
        end
        if (upgrades==0 || boss_frames==0) $fatal(1,"Coverage failure");
        $display("PASS four runs, %0d upgrades, %0d boss frames, peak %0d cycles",upgrades,boss_frames,peak);
        $finish;
    end
endmodule
