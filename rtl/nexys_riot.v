`timescale 1ns/1ps
module nexys_riot (
    input wire CLK100MHZ, CPU_RESETN,
    input wire BTNU, BTND, BTNL, BTNR, BTNC,
    input wire PS2_CLK, PS2_DATA,
    input wire [0:0] SW,
    output wire [7:0] LED,
    output wire [3:0] VGA_R,VGA_G,VGA_B,
    output wire VGA_HS,VGA_VS
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync=2'b11;
    (* ASYNC_REG = "TRUE" *) reg [5:0] buttons_meta=0, buttons_sync=0;
    wire reset=reset_sync[1];
    always @(posedge CLK100MHZ) begin
        reset_sync<={reset_sync[0],!CPU_RESETN};
        buttons_meta<={SW[0],BTNC,BTNU,BTND,BTNL,BTNR};
        buttons_sync<=buttons_meta;
    end

    wire [5:0] controls;
    wire [3:0] keyboard_direction, keyboard_aim;
    wire [2:0] keyboard_choice;
    wire keyboard_fire, keyboard_escape, keyboard_press;
    // A three-sample debounce adds no extra clock domain.
    wire [5:0] stable_sample;
    wire [2:0] mode,facing;
    wire [2:0] hearts;
    wire [9:0] player_x,player_y,spawn_x,spawn_y;
    wire [2:0] player_pose;
    wire [14:0] mobs_pose;
    wire [4:0] mobs_left;
    wire spawn_preview;
    wire [3:0] seconds_tens,seconds_ones,score_tens,score_ones;
    wire player_flash,muzzle,boss_active,boss_warning;
    wire [4:0] boss_health,boss_drop;
    wire boss_entering,boss_landing;
    wire [4:0] mobs_active,mobs_fast,mobs_flash,mobs_ranged,mobs_warning;
    wire [49:0] mobs_x,mobs_y;
    wire [11:0] shots_active;
    wire [119:0] shots_x,shots_y;
    wire [6:0] bolts_active;
    wire [69:0] bolts_x,bolts_y;
    wire [2:0] offer_left,offer_center,offer_right;
    wire [3:0] level,experience,experience_goal;
    wire [10:0] scan_x;
    wire [9:0] scan_y;
    wire visible,hs,vs,frame_tick;
    reg [5:0] prev_sample=0, older_sample=0;
    reg [5:0] filtered=0;
    reg keyboard_press_pending=0;
    reg [2:0] keyboard_choice_pending=0, board_choice_previous=0;
    wire [2:0] board_choice={filtered[0],filtered[4],filtered[1]};
    wire [2:0] choice=(board_choice & ~board_choice_previous) | keyboard_choice_pending | keyboard_choice;
    assign stable_sample=~((buttons_sync^prev_sample)|(prev_sample^older_sample));
    assign controls={filtered[5],
        filtered[4] | keyboard_fire | keyboard_press_pending,
        filtered[3:0] | keyboard_direction};
    always @(posedge CLK100MHZ) begin
        if (reset || keyboard_escape) keyboard_press_pending <= 0;
        else if (keyboard_press && (mode != 3'd1 || keyboard_fire)) keyboard_press_pending <= 1;
        else if (frame_tick) keyboard_press_pending <= 0;
        if (reset || mode!=3'd4 || frame_tick) keyboard_choice_pending <= 0;
        else keyboard_choice_pending <= keyboard_choice_pending | keyboard_choice;
        if (reset) board_choice_previous <= 0;
        else if (frame_tick) board_choice_previous <= board_choice;
    end
    always @(posedge CLK100MHZ) begin
        if (reset) begin prev_sample<=0; older_sample<=0; filtered<=0; end
        else if (frame_tick) begin
            older_sample<=prev_sample; prev_sample<=buttons_sync;
            filtered<=(filtered & ~stable_sample) | (buttons_sync & stable_sample);
        end
    end
    assign LED={mode==2,mode==3,boss_active,hearts>=5,hearts>=4,hearts>=3,hearts>=2,hearts>=1};

    vga_scan scan(.clk(CLK100MHZ),.reset(reset),.scan_x(scan_x),.scan_y(scan_y),
        .visible(visible),.hsync(hs),.vsync(vs),.frame_tick(frame_tick));
    ps2_keyboard keyboard(.clk(CLK100MHZ),.reset(reset),
        .ps2_clk(PS2_CLK),.ps2_data(PS2_DATA),.direction(keyboard_direction),
        .fire(keyboard_fire),.escape(keyboard_escape),
        .action_press(keyboard_press),.aim(keyboard_aim),.choice_press(keyboard_choice));
    riot_core game(.clk(CLK100MHZ),.reset(reset | keyboard_escape),.frame_tick(frame_tick),
        .buttons(controls[3:0]),.fire(controls[4]),.spread(controls[5]),
        .aim(keyboard_aim),.choice(choice),
        .mode(mode),.player_x(player_x),.player_y(player_y),.facing(facing),.hearts(hearts),
        .seconds_tens(seconds_tens),.seconds_ones(seconds_ones),
        .score_tens(score_tens),.score_ones(score_ones),
        .player_flash(player_flash),.muzzle(muzzle),.boss_active(boss_active),
        .boss_warning(boss_warning),.boss_health(boss_health),
        .boss_entering(boss_entering),.boss_landing(boss_landing),.boss_drop(boss_drop),
        .mobs_active(mobs_active),.mobs_x(mobs_x),.mobs_y(mobs_y),
        .mobs_fast(mobs_fast),.mobs_flash(mobs_flash),.shots_active(shots_active),
        .mobs_ranged(mobs_ranged),.mobs_warning(mobs_warning),
        .player_pose(player_pose),.mobs_pose(mobs_pose),.mobs_left(mobs_left),
        .spawn_preview(spawn_preview),.spawn_x(spawn_x),.spawn_y(spawn_y),
        .shots_x(shots_x),.shots_y(shots_y),.bolts_active(bolts_active),.bolts_x(bolts_x),.bolts_y(bolts_y),
        .offer_left(offer_left),.offer_center(offer_center),.offer_right(offer_right),
        .level(level),.experience(experience),.experience_goal(experience_goal));
    riot_display display(.clk(CLK100MHZ),.screen_x(scan_x[9:1]),.screen_y(scan_y[9:1]),
        .visible(visible),.hs(hs),.vs(vs),.mode(mode),.facing(facing),
        .player_x(player_x),.player_y(player_y),.hearts(hearts),
        .seconds_tens(seconds_tens),.seconds_ones(seconds_ones),
        .score_tens(score_tens),.score_ones(score_ones),
        .player_flash(player_flash),.muzzle(muzzle),.boss_active(boss_active),
        .boss_warning(boss_warning),.boss_health(boss_health),
        .boss_entering(boss_entering),.boss_landing(boss_landing),.boss_drop(boss_drop),
        .mobs_active(mobs_active),.mobs_x(mobs_x),.mobs_y(mobs_y),
        .mobs_fast(mobs_fast),.mobs_flash(mobs_flash),.shots_active(shots_active),
        .mobs_ranged(mobs_ranged),.mobs_warning(mobs_warning),
        .player_pose(player_pose),.mobs_pose(mobs_pose),.mobs_left(mobs_left),
        .spawn_preview(spawn_preview),.spawn_x(spawn_x),.spawn_y(spawn_y),
        .shots_x(shots_x),.shots_y(shots_y),.bolts_active(bolts_active),.bolts_x(bolts_x),.bolts_y(bolts_y),
        .offer_left(offer_left),.offer_center(offer_center),.offer_right(offer_right),
        .level(level),.experience(experience),.experience_goal(experience_goal),
        .rgb({VGA_R,VGA_G,VGA_B}),.out_hs(VGA_HS),.out_vs(VGA_VS));
endmodule
