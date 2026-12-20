`timescale 1ns/1ps
// Enumerate every build within six picks, both switch states and all
// eight random branches. A heal can be taken repeatedly after damage.
module offers_tb;
    reg clk=0,reset=1;
    always #5 clk=~clk;
    riot_core dut(.clk(clk),.reset(reset),.return_to_lobby(1'b0),.frame_tick(1'b0),
        .buttons(4'd0),.aim(4'd0),.choice(3'd0),.fire(1'b0),.pause_press(1'b0),.confirm_press(1'b0),
        .spread(1'b0),.weapon_select(1'b0));
    integer lvl,power,haste,triple,quick,range_up,hp,r,sw,draws=0,capped=0;
    wire [2:0] a=dut.offer_left,b=dut.offer_center,c=dut.offer_right;
    function invalid(input [2:0] kind);
        begin
            case(kind)
                0: invalid=power>=3;
                1: invalid=haste>=3;
                2: invalid=triple!=0;
                3: invalid=quick>=2;
                4: invalid=hp>=5;
                5: invalid=range_up!=0;
                default: invalid=1;
            endcase
        end
    endfunction
    initial begin
        repeat(4) @(negedge clk); reset=0;
        for (lvl=1;lvl<=7;lvl=lvl+1)
        for (power=1;power<=3;power=power+1)
        for (haste=0;haste<=3;haste=haste+1)
        for (triple=0;triple<=1;triple=triple+1)
        for (quick=0;quick<=2;quick=quick+1)
        for (range_up=0;range_up<=1;range_up=range_up+1)
        if (power+haste+triple+quick+range_up<=lvl)
        for (hp=1;hp<=5;hp=hp+1)
        for (r=0;r<8;r=r+1)
        for (sw=0;sw<=1;sw=sw+1) begin
            dut.power=power; dut.haste=haste; dut.triple=triple;
            dut.spread_now=sw || triple; dut.quick=quick; dut.long_range=range_up;
            dut.hearts=hp; dut.rng=r; dut.mode=1; dut.step=dut.FINISH_FRAME;
            dut.experience=15; dut.experience_goal=lvl+2; dut.level=lvl;
            @(negedge clk);
            if (lvl<7) begin
                if (dut.mode!==4 || invalid(a) || invalid(b) || (c!=7 && invalid(c)) ||
                    a==b || a==c || b==c || (sw && c==2))
                    $fatal(1,"Invalid draft %d %d %d at level %d",a,b,c,lvl);
                draws=draws+1;
            end else begin
                if (dut.mode!==1) $fatal(1,"Level 7 received a draft");
                capped=capped+1;
            end
        end
        $display("PASS %0d upgrade draws, %0d level cap checks",draws,capped);
        $finish;
    end
endmodule
