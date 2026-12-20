`timescale 1ns/1ps
module riot_core #(
    parameter TICKS_PER_SECOND = 72
)(
    input wire clk,
    input wire reset,
    input wire return_to_lobby,
    input wire frame_tick,
    input wire [3:0] buttons,    // up, down, left, right
    input wire [3:0] aim,
    input wire [2:0] choice,
    input wire fire,
    input wire confirm_press, pause_press,
    input wire spread,
    input wire weapon_select,
    output reg [2:0] mode,
    output reg second_stage,
    output reg shotgun_selected,
    output reg [9:0] player_x, player_y,
    output wire [2:0] player_pose,
    output reg [2:0] facing,
    output reg [2:0] hearts,
    output reg [3:0] seconds_tens, seconds_ones,
    output reg [3:0] score_tens, score_ones,
    output wire player_flash,
    output wire muzzle,
    output reg shot_sound, hit_sound, hurt_sound,
    output reg boss_active,
    output wire boss_warning,
    output wire [5:0] boss_health,
    output wire boss_entering, boss_landing,
    output wire [4:0] boss_drop,
    output reg [4:0] mobs_active,
    output wire [49:0] mobs_x, mobs_y,
    output wire [14:0] mobs_pose,
    output reg [4:0] mobs_left,
    output reg spawn_preview,
    output reg [9:0] spawn_x, spawn_y,
    output reg [4:0] mobs_fast,
    output wire [4:0] mobs_flash,
    output reg [11:0] shots_active,
    output wire [119:0] shots_x, shots_y,
    output reg [4:0] mobs_ranged,
    output wire [4:0] mobs_warning,
    output reg [6:0] bolts_active,
    output wire [69:0] bolts_x, bolts_y,
    output reg [2:0] offer_left, offer_center, offer_right,
    output reg [3:0] level,
    output reg [3:0] experience, experience_goal
);
    localparam TITLE = 0, PLAY = 1, CLEAR = 2, LOST = 3, UPGRADE = 4, PAUSED = 5;
    localparam WAIT_FRAME = 0, MOVE = 1, MOBS = 2, SPAWN = 3, SHOTS = 4,
               FIRE_PLAYER = 5, BOLTS = 6, FIRE_BOSS = 7, CONTACT = 8,
               SHOT_ADVANCE = 9, SHOT_COMPARE = 10, SHOT_APPLY = 11,
               MOB_READ = 12, MOB_MOVE = 13, BOLT_MOVE = 14, BOLT_APPLY = 15,
               FIRE_LANES = 16, CONTACT_READ = 17, PLAYER_CANDIDATE = 18,
               PLAYER_COMMIT = 19, MOB_CANDIDATE = 20, MOB_COMMIT = 21,
               SPAWN_CHECK = 22, ENEMY_FIRE = 23, FINISH_FRAME = 24,
               PLAYER_TEST = 25, MOB_TEST = 26, SPAWN_TEST = 27,
               SHOT_DELTA = 28, MOB_PLAN = 29, CONTACT_DELTA = 30, BOLT_TEST = 31,
               SPAWN_PLAN = 32, SHOT_VELOCITY = 33,
               PLAYER_CHECK = 34, MOB_CHECK = 35, SPAWN_COMPARE = 36;
    localparam RIGHT = 0, LEFT = 1, DOWN = 2, UP = 3;
    localparam [9:0] MIN_X=16, MAX_X=623, MIN_Y=16, MAX_Y=431;
    localparam [9:0] FIELD_X=639, FIELD_Y=447;
    localparam integer HIT_GRACE = TICKS_PER_SECOND * 3 / 4;
    localparam integer RANGED_PERIOD = TICKS_PER_SECOND*3;
    localparam integer RANGED_WARNING = TICKS_PER_SECOND*2/3;
    localparam integer DASH_PERIOD = TICKS_PER_SECOND*3;
    localparam integer DASH_TICKS = TICKS_PER_SECOND/8;
    localparam integer BOSS_PERIOD = TICKS_PER_SECOND*3;
    localparam integer WARNING_TICKS = TICKS_PER_SECOND*2/3;
    localparam integer BOSS_SLOT = 4;
    localparam [5:0] BOSS_MAX_HP = 36;
    localparam integer HANGAR_BOSS_PERIOD = TICKS_PER_SECOND*5/2;
    localparam integer BOSS_INTRO_TICKS = TICKS_PER_SECOND*4/9;
    localparam integer BOSS_LANDING_TICKS = TICKS_PER_SECOND/9;
    localparam [3:0] FIRST_LEVEL_GOAL = 3;
    localparam [2:0] NO_OFFER = 7;
    localparam integer LAST_NORMAL_SLOT = BOSS_SLOT-1;
    localparam integer OPENING_WARNING = TICKS_PER_SECOND/3;
    localparam integer OPENING_PAUSE = TICKS_PER_SECOND/12;
    localparam integer SPAWN_WARNING = TICKS_PER_SECOND*3/4;
    localparam integer SPAWN_PAUSE = TICKS_PER_SECOND*3/4;
    localparam integer CAST_POSE = TICKS_PER_SECOND/6;
    // Give each update state a local enable instead of decoding a shared
    // binary state bus at all entity and collision registers.
    (* fsm_encoding = "one-hot" *) reg [5:0] step;
    reg [3:0] slot;
    reg [7:0] tick_count;
    reg [7:0] spawn_wait, boss_wait, grace;
    reg [5:0] boss_intro_ticks;
    reg boss_phase_two;
    reg [1:0] opening_spawns;
    reg [4:0] motion_phase;
    reg player_walking;
    reg [4:0] walk_phase;
    // Carry the subpixel part separately for each direction. Mirrored taps
    // then cancel exactly, regardless of the current enemy animation frame.
    reg [3:0] fraction_r, fraction_l, fraction_d, fraction_u;
    reg [1:0] travel_x, travel_y;
    reg [2:0] enemy_walk_hold [0:BOSS_SLOT];
    reg [3:0] enemy_strike [0:BOSS_SLOT];
    reg [4:0] shot_wait;
    reg [3:0] next_round;
    reg alternating;
    reg [2:0] launch_index;
    reg [15:0] rng;
    reg [2:0] flash_time;
    reg fire_previous, fire_now, spread_now;
    reg [3:0] held, aim_held;
    reg [2:0] power, haste, quick;
    reg triple, long_range;
    reg [1:0] slide_axis;
    reg [7:0] enemy_cooldown [0:BOSS_SLOT];
    reg [2:0] enemy_aim [0:BOSS_SLOT];
    reg [2:0] spawn_kind;
    reg spawn_on_side, spawn_to_right, spawn_to_bottom, spawn_offset_positive;
    reg [9:0] spawn_offset;
    reg [9:0] enemy_x [0:BOSS_SLOT], enemy_y [0:BOSS_SLOT];
    reg [5:0] enemy_hp [0:BOSS_SLOT];
    reg [2:0] enemy_light [0:BOSS_SLOT];
    reg [9:0] shot_x [0:11], shot_y [0:11];
    reg [2:0] shot_dir [0:11], shot_damage [0:11];
    reg [5:0] shot_age [0:11];
    reg [9:0] bolt_x [0:6], bolt_y [0:6];
    reg [2:0] bolt_dir [0:6];
    reg [2:0] boss_aim;
    reg [9:0] work_x, work_y, next_x, next_y, delta_x, delta_y;
    reg [2:0] work_dir;
    reg signed [4:0] velocity_x, velocity_y;
    reg [2:0] target_slot;
    reg target_hit;
    reg [9:0] boss_aim_x, boss_aim_y;
    reg [9:0] object_delta_x [0:BOSS_SLOT], object_delta_y [0:BOSS_SLOT];
    reg [9:0] player_delta_x, player_delta_y;
    reg [9:0] contact_delta_x, contact_delta_y;
    reg [9:0] planned_mob_speed;
    reg [3:0] planned_mob_axes;
    reg [3:0] chase_axes;

    assign player_flash = grace != 0 && grace[2];
    assign muzzle = flash_time != 0;
    assign boss_health = boss_active ? enemy_hp[BOSS_SLOT] : 6'd0;
    assign boss_entering = boss_active && boss_intro_ticks!=0;
    assign boss_landing = boss_entering && boss_intro_ticks<=BOSS_LANDING_TICKS;
    assign boss_drop = boss_entering && !boss_landing ? boss_intro_ticks-BOSS_LANDING_TICKS : 5'd0;
    assign boss_warning = boss_active && !boss_entering && boss_wait <= WARNING_TICKS;
    assign player_pose = player_walking ? {1'b0,walk_phase[4:3]}+3'd1 : 3'd0;
    genvar n;
    generate
        for (n=0; n<=BOSS_SLOT; n=n+1) begin: gen_mobs
            wire [1:0] stride = motion_phase[4:3] ^ n;
            wire lunging = mobs_fast[n] && enemy_cooldown[n]<=DASH_TICKS;
            assign mobs_x[n*10+:10] = enemy_x[n];
            assign mobs_y[n*10+:10] = enemy_y[n];
            assign mobs_flash[n] = enemy_light[n] != 0;
            assign mobs_warning[n] = mobs_active[n] &&
                ((mobs_ranged[n] && enemy_cooldown[n] <= RANGED_WARNING) ||
                 (mobs_fast[n] && enemy_cooldown[n] <= RANGED_WARNING &&
                  enemy_cooldown[n] > DASH_TICKS));
            assign mobs_pose[n*3+:3] = n==BOSS_SLOT && boss_landing ? 3'd5 :
                lunging || enemy_strike[n]>CAST_POSE/2 ? 3'd6 :
                (mobs_warning[n] || (n==BOSS_SLOT && boss_warning)) ? 3'd5 :
                enemy_strike[n]!=0 ? 3'd7 :
                enemy_walk_hold[n]!=0 ? {1'b0,stride}+3'd1 : 3'd0;
        end
        for (n=0; n<12; n=n+1) begin: gen_shots
            assign shots_x[n*10+:10] = shot_x[n];
            assign shots_y[n*10+:10] = shot_y[n];
        end
        for (n=0; n<7; n=n+1) begin: gen_bolts
            assign bolts_x[n*10+:10] = bolt_x[n];
            assign bolts_y[n*10+:10] = bolt_y[n];
        end
    endgenerate

    function [9:0] distance;
        input [9:0] a, b;
        begin distance = a >= b ? a-b : b-a; end
    endfunction

    function [9:0] advance;
        input [9:0] position, low, high, speed;
        input positive, negative;
        begin
            advance = position;
            if (positive && !negative)
                advance = position > high - speed ? high : position + speed;
            if (negative && !positive)
                advance = position < low + speed ? low : position-speed;
        end
    endfunction

    function [2:0] heading;
        input right, left, down, up;
        begin
            if ((right || left) && (down || up)) heading = {1'b1,up,left};
            else if (down || up) heading = {2'b01,up};
            else heading = {2'b00,left};
        end
    endfunction

    function [2:0] aimed_direction;
        input [9:0] from_x, from_y, to_x, to_y, dx, dy;
        begin
            aimed_direction = heading(to_x>from_x && dx>=(dy>>1),
                                      to_x<from_x && dx>=(dy>>1),
                                      to_y>from_y && dy>=(dx>>1),
                                      to_y<from_y && dy>=(dx>>1));
        end
    endfunction

    function [3:0] direction_axes;
        input [2:0] dir;
        begin
            case (dir)
                0: direction_axes=4'b0001;
                1: direction_axes=4'b0010;
                2: direction_axes=4'b0100;
                3: direction_axes=4'b1000;
                4: direction_axes=4'b0101;
                5: direction_axes=4'b0110;
                6: direction_axes=4'b1001;
                7: direction_axes=4'b1010;
            endcase
        end
    endfunction

    wire [2:0] mob_slot = slot[2:0];
    wire [2:0] bolt_slot = slot[2:0];
    wire move_right = held[0] && !held[1], move_left = held[1] && !held[0];
    wire move_down = held[2] && !held[3], move_up = held[3] && !held[2];
    wire aim_right = aim_held[0] && !aim_held[1], aim_left = aim_held[1] && !aim_held[0];
    wire aim_down = aim_held[2] && !aim_held[3], aim_up = aim_held[3] && !aim_held[2];
    wire walking_x = (move_right && player_x!=MAX_X) || (move_left && player_x!=MIN_X);
    wire walking_y = (move_down && player_y!=MAX_Y) || (move_up && player_y!=MIN_Y);
    // Speeds in sixteenths of a pixel: 24/27/30 straight, 17/19/21 per
    // diagonal axis. At a map edge the free axis gets full straight speed.
    wire [3:0] fraction = walking_x && walking_y ?
        (quick==0 ? 4'd1 : quick==1 ? 4'd3 : 4'd5) :
        (quick==0 ? 4'd8 : quick==1 ? 4'd11 : 4'd14);
    wire [4:0] sum_x = {1'b0,move_left ? fraction_l : fraction_r} + fraction;
    wire [4:0] sum_y = {1'b0,move_up ? fraction_u : fraction_d} + fraction;
    wire step_x = travel_x!=0 && slide_axis!=2;
    wire step_y = travel_y!=0 && slide_axis!=1;
    wire active_boss = boss_active && mob_slot==BOSS_SLOT;
    wire dashing = mobs_fast[mob_slot] && enemy_cooldown[mob_slot] <= DASH_TICKS;
    wire [2:0] dash_direction = enemy_aim[mob_slot];
    wire [3:0] dash_axes = direction_axes(dash_direction);
    wire [3:0] route_axes = dashing ? dash_axes :
        slide_axis==1 ? chase_axes & 4'b0011 : slide_axis==2 ? chase_axes & 4'b1100 : chase_axes;
    wire route_diagonal = (|route_axes[1:0]) && (|route_axes[3:2]);
    wire [1:0] mob_phase = motion_phase[1:0] ^ mob_slot[1:0];
    wire [9:0] mob_speed = dashing ? ((route_diagonal && mob_phase[0]) ? 10'd1 : 10'd2) :
        mobs_fast[mob_slot] ? {9'd0,!(route_diagonal && mob_phase==0)} :
        {9'd0,mob_phase[0] || (!route_diagonal && !mobs_ranged[mob_slot] && mob_phase==2)};
    wire [2:0] toward_player = aimed_direction(work_x,work_y,player_x,player_y,delta_x,delta_y);
    wire [3:0] facing_axes = direction_axes(facing);
    wire [3:0] projectile_axes = direction_axes(work_dir);
    wire [3:0] boss_axes = direction_axes(boss_aim);
    wire [2:0] bolt_origin = mob_slot + 3'd3;
    // Contiguous ring for both single and triple shots. Reserving a group
    // of three for single fire used to overwrite every fourth live round.
    wire [3:0] firing_slot = shotgun_selected ? {1'b0,launch_index} : next_round;
    wire center_lane = shotgun_selected ? launch_index==2 : launch_index==1;
    // Damage I boosts alternate single shots, starting immediately.
    // Damage II boosts every shot. Only the middle lane gets the extra
    // damage on a multi-shot volley, so the two buffs do not multiply.
    wire [2:0] single_damage = power==1 ? 3'd1 :
                                (power==3 || alternating) ? 3'd2 : 3'd1;
    wire [2:0] launch_damage = shotgun_selected || spread_now ?
                                (center_lane ? power : 3'd1) : single_damage;
    wire [2:0] last_pellet = triple || spread_now ? 3'd6 : 3'd4;
    wire [9:0] bolt_speed = work_dir[2] && motion_phase[0] ? 10'd1 : 10'd2;
    wire [9:0] player_shot_x = advance(player_x,0,FIELD_X,13,facing_axes[0],facing_axes[1]);
    wire [9:0] player_shot_y = advance(player_y,0,FIELD_Y,13,facing_axes[2],facing_axes[3]);
    wire [9:0] lane_x = advance(next_x,0,FIELD_X,10,
        (facing_axes[2] && launch_index==2) || (facing_axes[3] && launch_index==0),
        (facing_axes[2] && launch_index==0) || (facing_axes[3] && launch_index==2));
    wire [9:0] lane_y = advance(next_y,0,FIELD_Y,10,
        (facing_axes[0] && launch_index==2) || (facing_axes[1] && launch_index==0),
        (facing_axes[0] && launch_index==0) || (facing_axes[1] && launch_index==2));
    // Positive drift is clockwise from the aim. Outer pellets travel a wider angle.
    function [9:0] shot_velocity;
        input [2:0] dir;
        input [3:0] shot_slot;
        input shotgun;
        reg signed [4:0] drift, dx, dy;
        begin
            case (shot_slot)
                0: drift=-2;
                1: drift=-1;
                3: drift=1;
                4: drift=2;
                5: drift=-3;
                6: drift=3;
                default: drift=0;
            endcase
            if (!shotgun) drift=0;
            case (dir)
                0: begin dx=7; dy=drift; end
                1: begin dx=-7; dy=-drift; end
                2: begin dx=-drift; dy=7; end
                3: begin dx=drift; dy=-7; end
                4: begin dx=5'sd5-drift; dy=5'sd5+drift; end
                5: begin dx=-5'sd5-drift; dy=5'sd5-drift; end
                6: begin dx=5'sd5+drift; dy=-5'sd5+drift; end
                7: begin dx=-5'sd5+drift; dy=-5'sd5-drift; end
            endcase
            shot_velocity={dx,dy};
        end
    endfunction
    wire [4:0] speed_x=velocity_x[4] ? -velocity_x : velocity_x;
    wire [4:0] speed_y=velocity_y[4] ? -velocity_y : velocity_y;
    wire [9:0] shot_next_x = advance(work_x,0,FIELD_X,{5'd0,speed_x},!velocity_x[4],velocity_x[4]);
    wire [9:0] shot_next_y = advance(work_y,0,FIELD_Y,{5'd0,speed_y},!velocity_y[4],velocity_y[4]);
    wire [9:0] bolt_next_x = advance(work_x,0,FIELD_X,bolt_speed,projectile_axes[0],projectile_axes[1]);
    wire [9:0] bolt_next_y = advance(work_y,0,FIELD_Y,bolt_speed,projectile_axes[2],projectile_axes[3]);
    wire [2:0] accepted_offer = choice[0] ? offer_left : choice[1] ? offer_center : offer_right;
    // Up to six picks. A completed category yields its slot to an
    // unowned perk, never a duplicate or a stat that has already capped.
    wire max_primary = power==3 && long_range;
    wire max_speed = haste==3 && quick==2;
    wire [2:0] speed_card = quick<2 && (haste==3 || rng[1]) ? 3 : 1;
    // With the spread switch on, skip its card where another distinct
    // upgrade is available. Always leave two choices on the last draft.
    wire side_perk = !triple && (!spread_now || quick==2 || haste==3);
    wire [2:0] first_card = max_speed ? 0 :
        !max_primary ? (!long_range && (power==3 || !rng[0]) ? 5 : 0) :
        side_perk ? 2 : speed_card==1 ? 3 : 1;
    wire ranged_in_position = mobs_ranged[mob_slot] && delta_x<128 && delta_y<128;
    wire moving_mob = !(active_boss && (boss_warning || boss_entering)) &&
                      !ranged_in_position && !mobs_warning[mob_slot];
    wire boss_due = !boss_active && seconds_tens==3 && seconds_ones==(second_stage ? 4'd5 : 4'd0);
    // Both stages reuse the same three bolts. At half health, swap
    // the two patterns and shorten the interval to two seconds.
    wire boss_fan = second_stage ^ boss_phase_two;
    wire [7:0] stage_boss_period = second_stage ? HANGAR_BOSS_PERIOD : BOSS_PERIOD;
    wire [7:0] stage_spawn_pause = second_stage ? TICKS_PER_SECOND/2 : SPAWN_PAUSE;
    function [2:0] fan_direction;
        input [2:0] dir;
        input clockwise;
        begin
            case (dir)
                0: fan_direction = clockwise ? 3'd4 : 3'd6;
                1: fan_direction = clockwise ? 3'd7 : 3'd5;
                2: fan_direction = clockwise ? 3'd5 : 3'd4;
                3: fan_direction = clockwise ? 3'd6 : 3'd7;
                4: fan_direction = clockwise ? 3'd2 : 3'd0;
                5: fan_direction = clockwise ? 3'd1 : 3'd2;
                6: fan_direction = clockwise ? 3'd0 : 3'd3;
                7: fan_direction = clockwise ? 3'd3 : 3'd1;
            endcase
        end
    endfunction
    wire spawn_fast = spawn_kind[2:1]==2'b00;
    wire spawn_ranged = spawn_kind[2] && spawn_kind[1:0]!=0;
    wire [9:0] spawn_side_x = advance(player_x,MIN_X,MAX_X,168,spawn_to_right,!spawn_to_right);
    wire [9:0] spawn_side_y = advance(player_y,MIN_Y,MAX_Y,113,spawn_to_bottom,!spawn_to_bottom);
    function within_reach;
        input [9:0] difference, reach;
        begin
            // The world is smaller than the coordinate modulus; values
            // near 1024 represent a small negative difference.
            within_reach = difference <= reach || difference >= 10'd0-reach;
        end
    endfunction

    // Register the shared separations before applying body or projectile
    // hitboxes. The extra clocks run entirely inside vertical blanking.
    always @(posedge clk) begin
        player_delta_x <= next_x-player_x;
        player_delta_y <= next_y-player_y;
        contact_delta_x <= work_x-player_x;
        contact_delta_y <= work_y-player_y;
        for (integer i=0; i<=BOSS_SLOT; i=i+1) begin
            object_delta_x[i] <= next_x-enemy_x[i];
            object_delta_y[i] <= next_y-enemy_y[i];
        end
    end
    wire player_candidate = step==PLAYER_CHECK;
    wire boss_candidate = (step==MOB_CHECK && active_boss) ||
                          (step==SPAWN_COMPARE && mob_slot==BOSS_SLOT);
    wire check_player = !player_candidate;
    wire [4:0] blocked_by_enemy;
    generate for(n=0;n<=BOSS_SLOT;n=n+1) begin: separation
        wire large_spacing = boss_candidate || (n==BOSS_SLOT);
        wire [9:0] dx=object_delta_x[n], dy=object_delta_y[n];
        wire blocks_player = large_spacing ? within_reach(dx,25) && within_reach(dy,27) :
                                              within_reach(dx,19) && within_reach(dy,21);
        wire blocks_enemy = large_spacing ? within_reach(dx,28) && within_reach(dy,30) :
                                             within_reach(dx,21) && within_reach(dy,23);
        assign blocked_by_enemy[n] = mobs_active[n] && (player_candidate || mob_slot!=n) &&
            (player_candidate ? blocks_player : blocks_enemy);
    end endgenerate
    wire blocked_by_player = boss_candidate ?
        within_reach(player_delta_x,25) && within_reach(player_delta_y,27) :
        within_reach(player_delta_x,19) && within_reach(player_delta_y,21);
    // Use a separate cycle for the collision reduction. These results are
    // consumed only at the following commit, still inside vertical blanking.
    reg blocked, can_move, can_slide;
    always @(posedge clk) begin
        blocked <= |blocked_by_enemy || (check_player && blocked_by_player);
        can_move <= mobs_active[mob_slot] && moving_mob;
        can_slide <= !dashing && (|chase_axes[1:0]) && (|chase_axes[3:2]);
    end
    wire contact_hit = active_boss ?
        within_reach(contact_delta_x,27) && within_reach(contact_delta_y,29) :
        within_reach(contact_delta_x,21) && within_reach(contact_delta_y,23);

    reg hit;
    reg [2:0] hit_slot;
    integer k;
    always @* begin
        hit = 0;
        hit_slot = 0;
        for (integer i=0; i<=BOSS_SLOT; i=i+1) begin
            if (mobs_active[i] && !(i==BOSS_SLOT && boss_entering) &&
                (i==BOSS_SLOT ?
                    within_reach(object_delta_x[i],13) && within_reach(object_delta_y[i],13) :
                    within_reach(object_delta_x[i],8) && within_reach(object_delta_y[i],9))) begin
                hit = 1;
                hit_slot = i[2:0];
            end
        end
    end

    task add_point;
        begin
            if (score_ones != 9) score_ones <= score_ones + 1'b1;
            else if (score_tens != 9) begin
                score_tens <= score_tens + 1'b1;
                score_ones <= 0;
            end
        end
    endtask

    task damage_player;
        begin
            if (hearts != 0 && grace == 0) begin
                hearts <= hearts - 1'b1;
                hurt_sound <= 1;
                grace <= HIT_GRACE;
                if (hearts == 1) mode <= LOST;
            end
        end
    endtask

    // Track horizontal edges even in battle, so moving through Esc cannot
    // change the saved stage. Remember the last lobby tap until frame_tick.
    reg [1:0] horizontal_previous, horizontal_pending;
    wire [1:0] horizontal_press = buttons[1:0] & ~horizontal_previous;
    wire [1:0] stage_press = (|horizontal_press) ? horizontal_press : horizontal_pending;
    always @(posedge clk) begin
        horizontal_previous <= reset ? 2'b00 : buttons[1:0];
        if (reset || return_to_lobby || mode!=TITLE || frame_tick)
            horizontal_pending <= 0;
        else if (|horizontal_press) horizontal_pending <= horizontal_press;
        if (reset) begin
            second_stage <= 0;
            shotgun_selected <= 0;
        end
        else if (mode==TITLE && frame_tick && !return_to_lobby) begin
            if (choice[0]) second_stage <= 0;
            else if (choice[1]) second_stage <= 1;
            else if (stage_press==2'b10) second_stage <= 0;
            else if (stage_press==2'b01) second_stage <= 1;
            if (weapon_select) shotgun_selected <= ~shotgun_selected;
        end
    end

    always @(posedge clk) begin
        shot_sound <= 0;
        hit_sound <= 0;
        hurt_sound <= 0;
        if (reset || return_to_lobby) begin
            mode <= TITLE;
            step <= WAIT_FRAME;
            slot <= 0;
            rng <= 16'hA721;
            fire_previous <= return_to_lobby && fire;
            fire_now <= 0;
            spread_now <= 0;
            held <= 0; aim_held <= 0;
            experience <= 0; experience_goal <= FIRST_LEVEL_GOAL;
            level <= 1; power <= 1; haste <= 0; quick <= 0; triple <= 0; long_range <= 0;
            offer_left <= 0; offer_center <= 0; offer_right <= 0;
            slide_axis <= 0; spawn_kind <= 0;
            facing <= RIGHT;
            player_x <= 320;
            player_y <= 224;
            hearts <= 5;
            seconds_tens <= 6;
            seconds_ones <= 0;
            score_tens <= 0;
            score_ones <= 0;
            tick_count <= 0;
            motion_phase <= 0;
            player_walking <= 0; walk_phase <= 0;
            fraction_r <= 0; fraction_l <= 0; fraction_d <= 0; fraction_u <= 0;
            travel_x <= 0; travel_y <= 0;
            spawn_wait <= 0;
            opening_spawns <= 0;
            spawn_preview <= 0;
            spawn_x <= 0; spawn_y <= 0;
            boss_wait <= 0;
            boss_phase_two <= 0;
            boss_intro_ticks <= 0;
            grace <= 0;
            shot_wait <= 0;
            flash_time <= 0;
            next_round <= 0; alternating <= 0;
            launch_index <= 0;
            boss_active <= 0;
            boss_aim <= 0;
            boss_aim_x <= 0;
            boss_aim_y <= 0;
            mobs_ranged <= 0;
            mobs_active <= 0;
            mobs_fast <= 0;
            mobs_left <= 0;
            shots_active <= 0;
            bolts_active <= 0;
            for (k=0; k<=BOSS_SLOT; k=k+1) begin
                enemy_x[k] <= 0; enemy_y[k] <= 0;
                enemy_hp[k] <= 0; enemy_light[k] <= 0;
                enemy_cooldown[k] <= 0; enemy_aim[k] <= 0;
                enemy_walk_hold[k] <= 0; enemy_strike[k] <= 0;
            end
            for (k=0; k<12; k=k+1) begin
                shot_x[k] <= 0; shot_y[k] <= 0; shot_dir[k] <= 0; shot_age[k] <= 0; shot_damage[k] <= 0;
            end
            for (k=0; k<7; k=k+1) begin
                bolt_x[k] <= 0; bolt_y[k] <= 0; bolt_dir[k] <= 0;
            end
        end else begin
            if (mode!=PAUSED) rng <= {rng[14:0],rng[15]^rng[13]^rng[12]^rng[10]};
            case (step)
                WAIT_FRAME: if (frame_tick) begin
                    fire_previous <= fire;
                    // Pause only between complete frames. No game counters
                    // run until another P edge returns us to PLAY.
                    if (mode==PAUSED) begin
                        if (pause_press) mode <= PLAY;
                    end else if (mode==PLAY && pause_press) begin
                        mode <= PAUSED;
                    end else if (mode == UPGRADE) begin
                        if ((|choice) && accepted_offer!=NO_OFFER) begin
                            case (accepted_offer)
                                0: begin power <= power+1'b1; alternating <= 1; end
                                1: haste <= haste+1'b1;
                                2: triple <= 1;
                                3: quick <= quick+1'b1;
                                4: hearts <= hearts>=4 ? 3'd5 : hearts+2'd2;
                                5: long_range <= 1;
                                default: begin end
                            endcase
                            level <= level+1'b1;
                            mode <= PLAY;
                        end
                    end else if (mode != PLAY) begin
                        if (confirm_press || (fire && !fire_previous)) begin
                            mode <= PLAY;
                            facing <= RIGHT;
                            player_x <= 320; player_y <= 224;
                            hearts <= 5;
                            score_tens <= 0; score_ones <= 0;
                            seconds_tens <= 6; seconds_ones <= 0;
                            tick_count <= 0;
                            motion_phase <= 0; player_walking <= 0; walk_phase <= 0;
                            fraction_r <= 0; fraction_l <= 0; fraction_d <= 0; fraction_u <= 0;
                            travel_x <= 0; travel_y <= 0;
                            spawn_wait <= 0;
                            opening_spawns <= 2;
                            spawn_preview <= 0;
                            boss_wait <= stage_boss_period;
                            boss_phase_two <= 0;
                            boss_intro_ticks <= 0;
                            grace <= 0; shot_wait <= 0; flash_time <= 0;
                            next_round <= 0; alternating <= 0;
                            boss_active <= 0;
                            mobs_active <= 0; mobs_fast <= 0; mobs_ranged <= 0;
                            experience <= 0; experience_goal <= FIRST_LEVEL_GOAL; level <= 1;
                            power <= 1; haste <= 0; quick <= 0; triple <= 0; long_range <= 0;
                            shots_active <= 0; bolts_active <= 0;
                        end
                    end else begin
                        held <= buttons; aim_held <= aim;
                        fire_now <= fire;
                        spread_now <= spread | triple;
                        step <= MOVE;
                    end
                end
                MOVE: begin
                    motion_phase <= motion_phase+1'b1;
                    player_walking <= 0;
                    walk_phase <= player_walking ? walk_phase+1'b1 : 5'd1;
                    travel_x <= walking_x ? {sum_x[4],!sum_x[4]} : 2'd0;
                    travel_y <= walking_y ? {sum_y[4],!sum_y[4]} : 2'd0;
                    if (walking_x && move_right) fraction_r <= sum_x[3:0];
                    if (walking_x && move_left)  fraction_l <= sum_x[3:0];
                    if (walking_y && move_down)  fraction_d <= sum_y[3:0];
                    if (walking_y && move_up)    fraction_u <= sum_y[3:0];
                    if (aim_right || aim_left || aim_down || aim_up)
                        facing <= heading(aim_right,aim_left,aim_down,aim_up);
                    else if (move_right || move_left || move_down || move_up)
                        facing <= heading(move_right,move_left,move_down,move_up);
                    if (grace != 0) grace <= grace - 1'b1;
                    if (shot_wait != 0) shot_wait <= shot_wait - 1'b1;
                    if (flash_time != 0) flash_time <= flash_time - 1'b1;
                    if (spawn_wait != 0) spawn_wait <= spawn_wait - 1'b1;
                    if (boss_entering) boss_intro_ticks <= boss_intro_ticks-1'b1;
                    else if (boss_active && boss_wait!=0) boss_wait <= boss_wait-1'b1;
                    slot <= 0;
                    slide_axis <= 0;
                    step <= PLAYER_CANDIDATE;
                    if (tick_count == TICKS_PER_SECOND-1) begin
                        tick_count <= 0;
                        if (seconds_tens == 0 && seconds_ones == 1) begin
                            seconds_ones <= 0;
                            mode <= LOST;
                            step <= WAIT_FRAME;
                        end else if (seconds_ones == 0) begin
                            seconds_tens <= seconds_tens - 1'b1;
                            seconds_ones <= 9;
                        end else seconds_ones <= seconds_ones - 1'b1;
                    end else tick_count <= tick_count + 1'b1;
                end
                PLAYER_CANDIDATE: begin
                    // Test each pixel separately so a two-pixel move can
                    // use the last free pixel before contact, then slide.
                    next_x <= advance(player_x,MIN_X,MAX_X,1,
                                      move_right && step_x,move_left && step_x);
                    next_y <= advance(player_y,MIN_Y,MAX_Y,1,
                                      move_down && step_y,move_up && step_y);
                    step <= PLAYER_TEST;
                end
                PLAYER_TEST: step <= PLAYER_CHECK;
                PLAYER_CHECK: step <= PLAYER_COMMIT;
                PLAYER_COMMIT: begin
                    if (!blocked) begin
                        player_x <= next_x;
                        player_y <= next_y;
                        if (next_x!=player_x || next_y!=player_y) player_walking <= 1;
                    end
                    if (blocked && travel_x!=0 && travel_y!=0 && slide_axis<2) begin
                        slide_axis <= slide_axis+1'b1;
                        step <= PLAYER_CANDIDATE;
                    end else if (!blocked && (travel_x[1] || travel_y[1])) begin
                        travel_x <= {1'b0,travel_x[1]};
                        travel_y <= {1'b0,travel_y[1]};
                        slide_axis <= 0;
                        step <= PLAYER_CANDIDATE;
                    end else step <= MOBS;
                end
                MOBS: begin
                    work_x <= enemy_x[mob_slot];
                    work_y <= enemy_y[mob_slot];
                    step <= MOB_READ;
                end
                MOB_READ: begin
                    delta_x <= distance(work_x,player_x);
                    delta_y <= distance(work_y,player_y);
                    step <= MOB_MOVE;
                end
                MOB_MOVE: begin
                    chase_axes <= direction_axes(toward_player);
                    if (mobs_active[mob_slot]) begin
                        if (enemy_walk_hold[mob_slot]!=0)
                            enemy_walk_hold[mob_slot] <= enemy_walk_hold[mob_slot]-1'b1;
                        if (enemy_strike[mob_slot]!=0)
                            enemy_strike[mob_slot] <= enemy_strike[mob_slot]-1'b1;
                        if (enemy_light[mob_slot] != 0)
                            enemy_light[mob_slot] <= enemy_light[mob_slot]-1'b1;
                        if (mobs_ranged[mob_slot] || mobs_fast[mob_slot]) begin
                            if (mobs_fast[mob_slot] && enemy_cooldown[mob_slot]==0)
                                enemy_cooldown[mob_slot] <= DASH_PERIOD;
                            else if (enemy_cooldown[mob_slot] != 0)
                                enemy_cooldown[mob_slot] <= enemy_cooldown[mob_slot]-1'b1;
                            if (enemy_cooldown[mob_slot]==RANGED_WARNING)
                                enemy_aim[mob_slot] <= toward_player;
                            if (enemy_cooldown[mob_slot]==RANGED_WARNING)
                                mobs_left[mob_slot] <= player_x<work_x;
                        end
                        if (active_boss && boss_warning && boss_wait==WARNING_TICKS) begin
                            boss_aim <= toward_player;
                            boss_aim_x <= work_x;
                            boss_aim_y <= work_y;
                            mobs_left[BOSS_SLOT] <= player_x<work_x;
                        end
                    end
                    slide_axis <= 0;
                    step <= MOB_PLAN;
                end
                MOB_PLAN: begin
                    planned_mob_speed <= mob_speed;
                    planned_mob_axes <= route_axes;
                    step <= MOB_CANDIDATE;
                end
                MOB_CANDIDATE: begin
                    next_x <= advance(work_x,MIN_X,MAX_X,planned_mob_speed,planned_mob_axes[0],planned_mob_axes[1]);
                    next_y <= advance(work_y,MIN_Y,MAX_Y,planned_mob_speed,planned_mob_axes[2],planned_mob_axes[3]);
                    step <= MOB_TEST;
                end
                MOB_TEST: step <= MOB_CHECK;
                MOB_CHECK: step <= MOB_COMMIT;
                MOB_COMMIT: begin
                    if (can_move && !blocked) begin
                        enemy_x[mob_slot] <= next_x;
                        enemy_y[mob_slot] <= next_y;
                        if (next_x!=work_x || next_y!=work_y)
                            enemy_walk_hold[mob_slot] <= 3'd5;
                        if (planned_mob_axes[1:0]!=0) mobs_left[mob_slot] <= planned_mob_axes[1];
                    end
                    if (can_move && blocked && slide_axis<2 && can_slide) begin
                        slide_axis <= slide_axis+1'b1;
                        step <= MOB_PLAN;
                    end else if (slot == BOSS_SLOT) begin slot <= 0; step <= SPAWN; end
                    else begin slot <= slot+1'b1; step <= MOBS; end
                end
                SPAWN: begin
                    if (boss_due) begin
                        spawn_to_right <= player_x < 320;
                        step <= SPAWN_PLAN;
                    end else if (spawn_wait==0 && !mobs_active[mob_slot]) begin
                        if (spawn_preview) begin
                            next_x <= spawn_x;
                            next_y <= spawn_y;
                            step <= SPAWN_TEST;
                        end else begin
                            // Open from two different sides with a chaser and then a charger.
                            spawn_on_side <= opening_spawns!=0 ? opening_spawns==2 : rng[0];
                            spawn_to_right <= player_x < 320;
                            spawn_to_bottom <= player_y < 224;
                            spawn_offset_positive <= rng[1];
                            spawn_offset <= {4'd0,rng[7:2]};
                            spawn_kind <= opening_spawns==2 ? (second_stage ? 3'd5 : 3'd2) :
                                          opening_spawns==1 ? 3'd0 :
                                          second_stage && rng[11] ? 3'd5 : rng[10:8];
                            step <= SPAWN_PLAN;
                        end
                    end else if (spawn_wait!=0 || slot==LAST_NORMAL_SLOT) begin
                        if (spawn_wait==0 && spawn_preview) begin
                            spawn_preview <= 0;
                            spawn_wait <= stage_spawn_pause;
                        end
                        slot <= 0;
                        step <= SHOTS;
                    end else slot <= slot+1'b1;
                end
                SPAWN_PLAN: begin
                    if (boss_due) begin
                        next_x <= spawn_side_x;
                        next_y <= {1'b0,player_y[8:6],6'd32};
                        slot <= BOSS_SLOT;
                        step <= SPAWN_TEST;
                    end else begin
                        spawn_x <= spawn_on_side ? spawn_side_x :
                            advance(player_x,MIN_X,MAX_X,spawn_offset,spawn_offset_positive,!spawn_offset_positive);
                        spawn_y <= spawn_on_side ?
                            advance(player_y,MIN_Y,MAX_Y,spawn_offset,spawn_offset_positive,!spawn_offset_positive) :
                            spawn_side_y;
                        spawn_preview <= 1;
                        spawn_wait <= opening_spawns!=0 ? OPENING_WARNING : SPAWN_WARNING;
                        slot <= 0;
                        step <= SHOTS;
                    end
                end
                SPAWN_TEST: step <= SPAWN_COMPARE;
                SPAWN_COMPARE: step <= SPAWN_CHECK;
                SPAWN_CHECK: begin
                    if (mob_slot==BOSS_SLOT && blocked) begin
                        // Centers are 64 pixels apart, so each normal enemy can block at most one.
                        next_y <= next_y==416 ? 10'd32 : next_y+10'd64;
                        step <= SPAWN_TEST;
                    end else begin
                        if (!blocked) begin
                            enemy_x[mob_slot] <= next_x;
                            enemy_y[mob_slot] <= next_y;
                            enemy_light[mob_slot] <= 0;
                            enemy_walk_hold[mob_slot] <= 0; enemy_strike[mob_slot] <= 0;
                            mobs_left[mob_slot] <= player_x < next_x;
                            mobs_active[mob_slot] <= 1;
                            if (mob_slot==BOSS_SLOT) begin
                                enemy_hp[BOSS_SLOT] <= BOSS_MAX_HP;
                                boss_active <= 1;
                                boss_intro_ticks <= BOSS_INTRO_TICKS;
                                boss_wait <= stage_boss_period;
                            end else begin
                                enemy_hp[mob_slot] <= spawn_fast ? 4'd3 : spawn_ranged ? 4'd4 : 4'd5;
                                enemy_cooldown[mob_slot] <= RANGED_PERIOD - {3'd0,rng[15:11]};
                                enemy_aim[mob_slot] <= 0;
                                mobs_fast[mob_slot] <= spawn_fast;
                                mobs_ranged[mob_slot] <= spawn_ranged;
                                if (opening_spawns!=0) opening_spawns <= opening_spawns-1'b1;
                                spawn_wait <= opening_spawns==2 ? OPENING_PAUSE :
                                              stage_spawn_pause + {4'd0,rng[7:4]};
                            end
                        end else spawn_wait <= 12;
                        if (mob_slot!=BOSS_SLOT) spawn_preview <= 0;
                        slot <= 0;
                        step <= SHOTS;
                    end
                end
                SHOTS: begin
                    work_x <= shot_x[slot]; work_y <= shot_y[slot]; work_dir <= shot_dir[slot];
                    step <= SHOT_VELOCITY;
                end
                SHOT_VELOCITY: begin
                    {velocity_x,velocity_y} <= shot_velocity(work_dir,slot,shotgun_selected);
                    step <= SHOT_ADVANCE;
                end
                SHOT_ADVANCE: begin
                    next_x <= shot_next_x; next_y <= shot_next_y;
                    step <= SHOT_DELTA;
                end
                SHOT_DELTA: step <= SHOT_COMPARE;
                SHOT_COMPARE: begin
                    target_hit <= hit; target_slot <= hit_slot;
                    step <= SHOT_APPLY;
                end
                SHOT_APPLY: begin
                    if (shots_active[slot]) begin
                        if (target_hit) begin
                            shots_active[slot] <= 0;
                            enemy_light[target_slot] <= 5;
                            hit_sound <= 1;
                            if (enemy_hp[target_slot] <= shot_damage[slot]) begin
                                mobs_active[target_slot] <= 0;
                                enemy_hp[target_slot] <= 0;
                                add_point();
                                if (target_slot == BOSS_SLOT) begin
                                    boss_active <= 0;
                                    bolts_active <= 0;
                                    mode <= CLEAR;
                                end else if (experience < 15) begin
                                    experience <= experience+1'b1;
                                end
                            end else enemy_hp[target_slot] <= enemy_hp[target_slot] - shot_damage[slot];
                        end else if (shot_age[slot]==0 || next_x==0 || next_x==FIELD_X ||
                                     next_y==0 || next_y==FIELD_Y) begin
                            shots_active[slot] <= 0;
                        end else begin
                            shot_x[slot] <= next_x; shot_y[slot] <= next_y;
                            shot_age[slot] <= shot_age[slot] - 1'b1;
                        end
                    end
                    if (slot == 11) begin slot <= 0; launch_index <= 0; step <= FIRE_PLAYER; end
                    else begin slot <= slot + 1'b1; step <= SHOTS; end
                    if (shots_active[slot] && target_hit && target_slot==BOSS_SLOT && enemy_hp[BOSS_SLOT]<=shot_damage[slot])
                        step <= WAIT_FRAME;
                end
                FIRE_PLAYER: begin
                    if (fire_now && shot_wait == 0) begin
                        next_x <= player_shot_x;
                        next_y <= player_shot_y;
                        step <= FIRE_LANES;
                    end else step <= BOLTS;
                end
                FIRE_LANES: begin
                        shots_active[firing_slot] <= 1;
                        if (!shotgun_selected) next_round <= next_round==11 ? 0 : next_round+1'b1;
                        shot_x[firing_slot] <= !shotgun_selected && spread_now ? lane_x : next_x;
                        shot_y[firing_slot] <= !shotgun_selected && spread_now ? lane_y : next_y;
                        shot_dir[firing_slot] <= facing;
                        shot_age[firing_slot] <= shotgun_selected ? (long_range ? 6'd22 : 6'd15) :
                                                spread_now ? (long_range ? 6'd51 : 6'd24) :
                                                long_range ? 6'd52 : 6'd35;
                        shot_damage[firing_slot] <= launch_damage;
                        if (launch_index == (shotgun_selected ? last_pellet : spread_now ? 3'd2 : 3'd0)) begin
                            shot_wait <= shotgun_selected ? 5'd29-{haste,1'b0} :
                                         spread_now ? 5'd19-{haste,1'b0} : 5'd9-{2'b0,haste};
                            alternating <= ~alternating;
                            flash_time <= 3;
                            shot_sound <= 1;
                            step <= BOLTS;
                        end else launch_index <= launch_index + 1'b1;
                end
                BOLTS: begin
                    work_x <= bolt_x[bolt_slot]; work_y <= bolt_y[bolt_slot];
                    work_dir <= bolt_dir[bolt_slot];
                    step <= BOLT_MOVE;
                end
                BOLT_MOVE: begin
                    next_x <= bolt_next_x; next_y <= bolt_next_y;
                    step <= BOLT_TEST;
                end
                BOLT_TEST: step <= BOLT_APPLY;
                BOLT_APPLY: begin
                    if (bolts_active[bolt_slot]) begin
                        bolt_x[bolt_slot] <= next_x; bolt_y[bolt_slot] <= next_y;
                        if (next_x==0 || next_x==FIELD_X || next_y==0 || next_y==FIELD_Y)
                            bolts_active[bolt_slot] <= 0;
                        if (within_reach(player_delta_x,8) && within_reach(player_delta_y,8)) begin
                            bolts_active[bolt_slot] <= 0;
                            damage_player();
                        end
                    end
                    if (slot == 6) begin slot <= 0; step <= FIRE_BOSS; end
                    else begin slot <= slot + 1'b1; step <= BOLTS; end
                end
                FIRE_BOSS: begin
                    // Test once after all player hits. Restart the warning
                    // even if the old attack was about to fire. MOVE counts
                    // down before MOB_MOVE locks the aim on the next tick.
                    if (boss_active && !boss_phase_two && boss_health <= BOSS_MAX_HP/2) begin
                        boss_phase_two <= 1;
                        boss_wait <= WARNING_TICKS+1;
                    end else if (boss_active && !boss_entering && boss_wait==0) begin
                        for (k=0; k<3; k=k+1) begin
                            bolt_x[k] <= advance(boss_aim_x,0,FIELD_X,15,boss_axes[2] && k==2 || boss_axes[3] && k==0,
                                                 boss_axes[2] && k==0 || boss_axes[3] && k==2);
                            bolt_y[k] <= advance(boss_aim_y,0,FIELD_Y,15,boss_axes[0] && k==2 || boss_axes[1] && k==0,
                                                 boss_axes[0] && k==0 || boss_axes[1] && k==2);
                            bolt_dir[k] <= boss_fan && k!=1 ? fan_direction(boss_aim,k==2) : boss_aim;
                        end
                        bolts_active[2:0] <= 3'b111;
                        boss_wait <= boss_phase_two ? TICKS_PER_SECOND*2 : stage_boss_period;
                        enemy_strike[BOSS_SLOT] <= CAST_POSE;
                    end
                    slot <= 0;
                    step <= ENEMY_FIRE;
                end
                ENEMY_FIRE: begin
                    if (mobs_active[mob_slot] && mobs_ranged[mob_slot] && enemy_cooldown[mob_slot]==0) begin
                        bolt_x[bolt_origin] <= enemy_x[mob_slot];
                        bolt_y[bolt_origin] <= enemy_y[mob_slot];
                        bolt_dir[bolt_origin] <= enemy_aim[mob_slot];
                        bolts_active[bolt_origin] <= 1;
                        enemy_cooldown[mob_slot] <= RANGED_PERIOD;
                        enemy_strike[mob_slot] <= CAST_POSE;
                    end
                    if (slot==LAST_NORMAL_SLOT) begin slot <= 0; step <= CONTACT; end
                    else slot <= slot+1'b1;
                end
                CONTACT: begin
                    work_x <= enemy_x[mob_slot];
                    work_y <= enemy_y[mob_slot];
                    step <= CONTACT_DELTA;
                end
                CONTACT_DELTA: step <= CONTACT_READ;
                CONTACT_READ: begin
                    if (mobs_active[mob_slot] && contact_hit && !(active_boss && boss_entering)) begin
                        damage_player();
                        if (grace==0 && hearts!=0 && !mobs_warning[mob_slot] && !(active_boss && boss_warning)) begin
                            enemy_strike[mob_slot] <= CAST_POSE;
                            mobs_left[mob_slot] <= player_x<work_x;
                        end
                    end
                    if (slot == BOSS_SLOT) step <= FINISH_FRAME;
                    else begin slot <= slot + 1'b1; step <= CONTACT; end
                end
                FINISH_FRAME: begin
                    if (mode==PLAY && experience>=experience_goal && level<7) begin
                        experience <= experience-experience_goal;
                        experience_goal <= experience_goal+1'b1;
                        offer_left <= first_card;
                        offer_center <= max_speed ? 5 : speed_card;
                        offer_right <= !spread_now && !triple && first_card!=2 && (hearts==5 || rng[2]) ? 2 :
                                       hearts<5 ? 4 : NO_OFFER;
                        mode <= UPGRADE;
                    end
                    step <= WAIT_FRAME;
                end
                default: step <= WAIT_FRAME;
            endcase
        end
    end
endmodule
