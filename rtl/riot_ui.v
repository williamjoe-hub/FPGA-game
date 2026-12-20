`timescale 1ns/1ps
// All menu art shares one tile dictionary. One new pixel every clock. The
// renderer and VGA sync are delayed together in riot_display.
module riot_ui (
    input wire clk, frame_tick,
    input wire [8:0] x,y,
    input wire [2:0] mode,hearts,
    input wire second_stage,shotgun_selected,boss_entering,
    input wire [3:0] seconds_tens,seconds_ones,score_tens,score_ones,
    input wire [3:0] level,experience,experience_goal,
    input wire [2:0] offer_left,offer_center,offer_right,
    output reg opaque,
    output wire [11:0] color,
    output wire [1:0] shade,
    output wire pulse
);
    localparam LOBBY=0, PLAY=1, CLEAR=2, LOST=3, UPGRADE=4, PAUSED=5;
    localparam [11:0] MINT=12'h6fd, GOLD=12'hfd7, NIGHT=12'h012;
    reg [10:0] layout [0:16383];
    reg [6:0] tiles [0:131071];
    (* ram_style = "block", rom_style = "block" *) reg [11:0] palette [0:127];
    reg [4:0] numbers [0:127];
    initial begin
        $readmemh("ui_map.mem",layout);
        $readmemh("ui_tiles.mem",tiles);
        $readmemh("ui_palette.mem",palette);
        $readmemh("ui_digits.mem",numbers);
    end

    reg [7:0] frames=0, age=0;
    reg [2:0] previous_mode=LOBBY;
    reg [5:0] boss_notice=0;
    reg boss_previous=0;
    wire result=mode==CLEAR || mode==LOST;
    wire paused=mode==PAUSED;
    wire modal=result || mode==UPGRADE || paused;
    wire two_cards=offer_right==7;
    wire urgent=seconds_tens==0 || (seconds_tens==1 && seconds_ones==0);
    wire clock_empty={seconds_tens,seconds_ones}==0;
    assign pulse=frames[4];
    // Do not replay the objective when resuming or leaving an upgrade.
    always @(posedge clk) begin
        previous_mode<=mode;
        boss_previous<=boss_entering;
        if (mode!=previous_mode)
            age<=(previous_mode==UPGRADE || previous_mode==PAUSED) && mode==PLAY ? 8'd255 : 8'd0;
        else if (frame_tick && age!=255) age<=age+1'b1;
        if (frame_tick && !paused) frames<=frames+1'b1;
        if (mode!=PLAY && !paused) boss_notice<=0;
        else if (boss_entering && !boss_previous) boss_notice<=60;
        else if (!paused && frame_tick && boss_notice!=0) boss_notice<=boss_notice-1'b1;
    end
    wire notice=boss_entering || boss_notice!=0;
    wire show_intro=mode==PLAY && (notice || age<88);
    // Briefly hold the last playfield before bringing up the result.
    wire wait_result=result && age<12;
    assign shade=!modal ? 0 : wait_result ? (age<6 ? 0 : 1) : 2;
    wire [7:0] ease_age=result ? age-8'd12 : age;
    reg [8:0] slide=0;
    // Integer ease-out. Keep the panel and all digits on the same row.
    always @(posedge clk) begin
        case (ease_age)
            0: slide<=12;
            1: slide<=10;
            2: slide<=8;
            3: slide<=6;
            4: slide<=5;
            5: slide<=4;
            6: slide<=3;
            7,8: slide<=2;
            9,10,11: slide<=1;
            default: slide<=0;
        endcase
        if (!modal) slide<=0;
    end
    wire [8:0] panel_y=y-slide;
    wire [8:0] card_x=x-(two_cards ? 9'd96 : 9'd40);
    wire [8:0] card_y=panel_y-9'd112;
    wire [1:0] column=x<(two_cards ? 208 : 152) ? 0 : (two_cards || x<264) ? 1 : 2;
    wire [8:0] inside_x=column==0 ? card_x : column==1 ? (two_cards ? x-9'd208 : x-9'd152) : x-9'd264;
    wire [2:0] offer=column==0 ? offer_left : column==1 ? offer_center : offer_right;
    wire [2:0] artwork=(offer==2 && shotgun_selected) ? 3'd6 : offer;
    wire in_offer=two_cards ? (x>=96 && x<192 || x>=208 && x<304) :
                              (x>=40 && x<136 || x>=152 && x<248 || x>=264 && x<360);
    wire card=mode==UPGRADE && in_offer && panel_y>=112 && panel_y<224;
    wire header=mode!=LOBBY && y<36;
    wire weapon=header && x>=232 && x<296 && y>=10 && y<26;
    wire banner=show_intro && y>=44 && y<76;
    wire [7:0] page=mode==UPGRADE ? 40 : mode==CLEAR ? 80 : clock_empty ? 160 : 120;

    // Register mutually exclusive layer addresses before the wide map mux.
    reg [13:0] panel_addr,offer_addr,hud_addr,ribbon_addr;
    reg [5:0] normal_uv,panel_uv,ribbon_uv,weapon_uv;
    reg is_card,is_header,is_weapon,is_banner,show_panel;
    wire [8:0] label_y=y-9'd10;
    wire [8:0] ribbon_y=y-9'd44;
    always @(posedge clk) begin
        // Rows 248..255 hold the 64-pixel pause panel.
        panel_addr<={paused ? {5'b11111,panel_y[5:3]} : mode==LOBBY ? {2'b0,y[8:3]} : page+panel_y[8:3],x[8:3]};
        // Each offer uses 14 rows of 16 tiles inside a 256-tile slot.
        offer_addr<={8'd54+artwork,card_y[6:3],inside_x[6:3]};
        hud_addr<=weapon ? {shotgun_selected ? 8'd246+label_y[3] : 8'd244+label_y[3],x[8:3]-6'd29}
                         : {8'd200+y[5:3],x[8:3]};
        ribbon_addr<={(notice ? 8'd205 : 8'd209)+ribbon_y[4:3],x[8:3]};
        normal_uv<={y[2:0],x[2:0]};
        panel_uv<={panel_y[2:0],x[2:0]};
        ribbon_uv<={ribbon_y[2:0],x[2:0]};
        weapon_uv<={label_y[2:0],x[2:0]};
        is_card<=card;
        is_header<=header; is_weapon<=weapon; is_banner<=banner;
        show_panel<=paused ? panel_y>=128 && panel_y<192 :
                           mode==LOBBY || (modal && !wait_result);
    end
    reg [13:0] map_addr;
    reg [5:0] uv2,uv3;
    reg [10:0] tile_index;
    reg [16:0] tile_addr;
    reg [6:0] pixel;
    reg [6:0] rom_data;
    always @(posedge clk) begin
        map_addr<=is_header ? hud_addr : is_banner ? ribbon_addr :
                  is_card ? offer_addr : show_panel ? panel_addr : 14'd63;
        uv2<=is_weapon ? weapon_uv : is_banner ? ribbon_uv :
             is_header ? normal_uv : panel_uv;
        tile_index<=layout[map_addr]; uv3<=uv2;
        tile_addr<={tile_index,uv3};
        // Register the bank mux separately from the palette lookup.
        rom_data<=tiles[tile_addr];
        pixel<=rom_data;
    end

    // Live ink slots let the same piece of art serve either selection.
    wire gun_row=y>=200;
    wire right_side=gun_row ? x>=232 : x>=200;
    wire selected=gun_row ? right_side==shotgun_selected : right_side==second_stage;
    wire [11:0] accent=right_side ? GOLD : MINT;
    wire [11:0] time_ink=urgent ? 12'hf76 : 12'hffe;
    wire [2:0] heart_idx=x<28 ? 0 : x<46 ? 1 : x<64 ? 2 : x<82 ? 3 : 4;
    wire filled=heart_idx<hearts;
    reg [11:0] main_ink, shadow_ink;
    always @(posedge clk) begin
        main_ink<=header ? (x<104 ? (filled ? 12'hf65 : 12'h367) : time_ink) :
                           selected ? accent : 12'h59a;
        shadow_ink<=header ? (filled ? 12'hfba : 12'h489) :
                    !selected ? 12'h123 : right_side ? 12'h431 : 12'h043;
    end
    // Normalize the experience track to its actual goal of 3..8 kills.
    reg [5:0] xp_step,xp_end;
    reg [5:0] xp_raw;
    always @(posedge clk) begin
        case(experience_goal)
            3: xp_step<=16;
            4: xp_step<=12;
            5: xp_step<=10;
            6: xp_step<=8;
            7: xp_step<=7;
            default: xp_step<=6;
        endcase
        xp_raw<=xp_step*experience;
        xp_end<=level>=7 ? 6'd48 : experience_goal==5 ? xp_raw-experience[3:1] :
                experience_goal==7 && experience>=4 ? xp_raw-1'b1 : xp_raw;
    end
    reg [11:0] ink2,ink3,ink4,ink5,ink6;
    reg [11:0] dark2,dark3,dark4,dark5,dark6;
    reg [5:0] select_pipe,xp_pipe;
    reg [5:0] arrow_pipe;
    always @(posedge clk) begin
        ink2<=main_ink; ink3<=ink2; ink4<=ink3; ink5<=ink4; ink6<=ink5;
        dark2<=shadow_ink; dark3<=dark2; dark4<=dark3; dark5<=dark4; dark6<=dark5;
        select_pipe<={select_pipe[4:0],selected};
        arrow_pipe<={arrow_pipe[4:0],y>=250};
        xp_pipe<={xp_pipe[4:0],header && y>=23 && y<27 && x>=114 && x<162 &&
                  x<9'd114+xp_end};
    end

    // A digit occupies 16x16 including optical margins. Digit pixels are
    // composed over the original art, retaining the card's key background.
    reg [8:0] dx1,dy1;
    reg [3:0] value1;
    reg valid1;
    reg [11:0] tint1,tint2,tint3,tint4,tint5,tint6;
    always @(posedge clk) begin
        dx1<=0; dy1<=0; value1<=0; valid1<=0; tint1<=12'hffe;
        if (header) begin
            valid1<=1;
            if (x<170) begin
                dx1<=x-9'd139; dy1<=y-9'd6; value1<=level; tint1<=12'h7ef;
            end else if (x<310) begin
                dx1<=x-(x<200 ? 9'd184 : 9'd200); dy1<=y-9'd10;
                value1<=x<200 ? seconds_tens : seconds_ones; tint1<=time_ink;
            end else begin
                dx1<=x-(x<366 ? 9'd350 : 9'd366); dy1<=y-9'd10;
                value1<=x<366 ? score_tens : score_ones; tint1<=GOLD;
            end
        end else if (card) begin
            dx1<=inside_x-9'd40; dy1<=panel_y-9'd120;
            value1<=column+4'd1; valid1<=1; tint1<=NIGHT;
        end else if (result && !wait_result) begin
            valid1<=1; dy1<=panel_y-9'd176;
            if (x<149) begin
                dx1<=x-(x<98 ? 9'd82 : 9'd98);
                value1<=x<98 ? score_tens : score_ones;
            end else if (x<251) begin
                dx1<=x-9'd192; value1<=level;
            end else begin
                dx1<=x-(x<302 ? 9'd286 : 9'd302);
                value1<=x<302 ? seconds_tens : seconds_ones;
            end
        end
    end
    wire [8:0] digit_x=dx1-9'd3, digit_y=dy1-9'd1;
    reg [4:0] bits2;
    reg [2:0] bit2;
    reg valid2,number3,number4,number5,number6;
    always @(posedge clk) begin
        bits2<=numbers[{value1,digit_y[3:1]}];
        bit2<=3'd4-digit_x[3:1];
        valid2<=valid1 && digit_x<10 && digit_y<14;
        number3<=valid2 && bits2[bit2]; number4<=number3; number5<=number4; number6<=number5;
        tint2<=tint1; tint3<=tint2; tint4<=tint3; tint5<=tint4; tint6<=tint5;
    end
    // Keep the palette read synchronous and unconditional. Register live
    // inks alongside it so the wide tile ROM never drives an RGB decoder.
    reg [11:0] fixed_color, live_color;
    reg live;
    assign color=live ? live_color : fixed_color;
    always @(posedge clk) begin
        fixed_color<=palette[pixel];
        live<=number6 || xp_pipe[5] || pixel<8;
        opaque<=pixel!=0 || number6 || xp_pipe[5];
        if (number6) live_color<=tint6;
        else if (xp_pipe[5]) live_color<=MINT;
        else case(pixel)
            1: live_color<=ink6;
            2: live_color<=frames[5] ? 12'hbff : 12'h378;
            3: live_color<=dark6;
            4: live_color<=select_pipe[5] ? ink6 : 12'h245;
            5: live_color<=select_pipe[5] ? 12'hffe : 12'hbcd;
            6: live_color<=select_pipe[5] ? NIGHT : 12'h245;
            7: live_color<=arrow_pipe[5] ? (frames[5] ? 12'h085 : 12'h043) :
                                       (frames[5] ? 12'hbff : 12'h59a);
            default: live_color<=NIGHT;
        endcase
    end
endmodule
