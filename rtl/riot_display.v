`timescale 1ns/1ps
module riot_display (
    input wire clk, frame_tick,
    input wire [8:0] screen_x,screen_y,
    input wire visible, hs,vs,
    input wire [2:0] mode, facing,
    input wire second_stage,
    input wire shotgun_selected,
    input wire [9:0] player_x,player_y,
    input wire [2:0] player_pose,
    input wire [2:0] hearts,
    input wire [3:0] seconds_tens,seconds_ones,score_tens,score_ones,
    input wire player_flash,muzzle,boss_active,boss_warning,
    input wire [5:0] boss_health,
    input wire [4:0] boss_drop,
    input wire boss_entering,boss_landing,
    input wire [3:0] level,experience,experience_goal,
    input wire [4:0] mobs_active,mobs_fast,mobs_flash,
    input wire [4:0] mobs_ranged,mobs_warning,
    input wire [2:0] offer_left,offer_center,offer_right,
    input wire [49:0] mobs_x,mobs_y,
    input wire [14:0] mobs_pose,
    input wire [4:0] mobs_left,
    input wire spawn_preview,
    input wire [9:0] spawn_x,spawn_y,
    input wire [11:0] shots_active,
    input wire [119:0] shots_x,shots_y,
    input wire [6:0] bolts_active,
    input wire [69:0] bolts_x,bolts_y,
    output reg [11:0] rgb,
    output reg out_hs, out_vs
);
    // A 400x300 logical canvas is sampled twice in each direction.
    // Sprite frames store RGB444 plus an explicit opacity bit.
    reg [12:0] sprites [0:49151];
    initial $readmemh("sprites.mem", sprites);
    localparam integer BOSS_SLOT = 4;
    localparam integer PLAYER_RADAR_SLOT = BOSS_SLOT+1;
    localparam [9:0] FIELD_W=640, FIELD_H=448;

    // The camera is centered on the player until it meets a map boundary.
    wire [9:0] camera_x = player_x<200 ? 10'd0 :
                          player_x>440 ? 10'd240 : player_x-10'd200;
    wire [9:0] camera_y = player_y<132 ? 10'd0 :
                          player_y>316 ? 10'd184 : player_y-10'd132;
    reg [8:0] projected_x,projected_y,x,y;
    reg [9:0] world_x,world_y,wx,wy;
    reg [9:0] gx,gy;
    reg raster_visible,raster_hs,raster_vs,vis_0,hs_0,vs_0;
    always @(posedge clk) begin
        projected_x<=screen_x; projected_y<=screen_y;
        world_x<=camera_x+screen_x;
        world_y<=camera_y+screen_y-10'd36;
        raster_visible<=visible; raster_hs<=hs; raster_vs<=vs;

        x<=projected_x; y<=projected_y;
        wx<=world_x; wy<=world_y;
        gx<=world_x+10'd24-player_x;
        gy<=world_y+10'd24-player_y;
        vis_0<=raster_visible; hs_0<=raster_hs; vs_0<=raster_vs;
    end

    wire ui_opaque, pulse;
    wire [1:0] shade;
    wire [11:0] ui_color;
    riot_ui ui(.clk(clk),.frame_tick(frame_tick),.x(screen_x),.y(screen_y),
        .mode(mode),.hearts(hearts),.second_stage(second_stage),.shotgun_selected(shotgun_selected),
        .boss_entering(boss_entering),.seconds_tens(seconds_tens),.seconds_ones(seconds_ones),
        .score_tens(score_tens),.score_ones(score_ones),
        .level(level),.experience(experience),.experience_goal(experience_goal),
        .offer_left(offer_left),.offer_center(offer_center),.offer_right(offer_right),
        .opaque(ui_opaque),.color(ui_color),.shade(shade),.pulse(pulse));

    wire arena = y>=36;
    reg [4:0] drop_q;
    reg boss_warn_q;
    always @(posedge clk) begin
        drop_q<=boss_drop;
        boss_warn_q<=boss_warning;
    end
    wire [9:0] px = wx + 10'd16 - player_x;
    wire [9:0] py = wy + 10'd16 - player_y;
    wire [4:0] mob_box;
    wire [4:0] mob_in_shape;
    wire [24:0] local_x, local_y;
    wire [11:0] shot_pixel;
    wire [6:0] bolt_pixel;
    wire [4:0] warning_pixel,shadow_pixel;
    wire [11:0] shot_core;
    wire [6:0] bolt_core;
    wire [5:0] radar_pixel;
    wire boss_impact_pixel;
    // Both positions share the same low six bits, so the radar dots use
    // one coordinate calculation whether the panel is on the right or left.
    wire radar_on_left=player_x>=556 && player_y>=392;
    genvar i;
    generate for (i=0;i<=BOSS_SLOT;i=i+1) begin: boxes
        reg [9:0] dx,dy;
        wire [9:0] drop = i==BOSS_SLOT ? {5'd0,drop_q} : 10'd0;
        wire [9:0] sprite_y = dy+drop;
        always @(posedge clk) begin
            dx<=world_x+10'd16-mobs_x[10*i+:10];
            dy<=world_y+10'd16-mobs_y[10*i+:10];
        end
        // Trim the transparent perimeter so adjacent mobs remain readable.
        assign mob_box[i]=mobs_active[i] && dx<32 && sprite_y<32;
        assign mob_in_shape[i] = dx>=4 && dx<28 && dy>=3 && dy<29;
        assign shadow_pixel[i]=mobs_active[i] && dy>=24 && dy<29 &&
            (dx>=9 && dx<23 || (dy>=25 && dy<28 && dx>=6 && dx<26));
        assign warning_pixel[i] = (i==BOSS_SLOT || mobs_warning[i]) && dx<32 && dy<32 &&
                                  ((dx<3 || dx>=29) && (dy<9 || dy>=23) ||
                                   (dy<3 || dy>=29) && (dx<9 || dx>=23));
        assign local_x[5*i+:5]=mobs_left[i] ? ~dx[4:0] : dx[4:0];
        assign local_y[5*i+:5]=sprite_y[4:0];
        if (i==BOSS_SLOT) begin: impact
            assign boss_impact_pixel=boss_landing &&
                ((dy>=26 && dy<29 && (dx>=1009 || dx<47)) ||
                 (dy>=30 && dy<32 && (dx>=1017 || dx<39)));
        end
    end
    for (i=0;i<12;i=i+1) begin: player_shots
        reg [9:0] dx,dy;
        always @(posedge clk) begin
            dx<=world_x+10'd3-shots_x[10*i+:10];
            dy<=world_y+10'd3-shots_y[10*i+:10];
        end
        assign shot_pixel[i]=shots_active[i] && dx<6 && dy<6 &&
            (dx[2:0]==2 || dx[2:0]==3 || dy[2:0]==2 || dy[2:0]==3);
        assign shot_core[i]=shots_active[i] && dx<4 && dx>=2 && dy<4 && dy>=2;
    end
    for (i=0;i<7;i=i+1) begin: enemy_shots
        reg [9:0] dx,dy;
        always @(posedge clk) begin
            dx<=world_x+10'd4-bolts_x[10*i+:10];
            dy<=world_y+10'd4-bolts_y[10*i+:10];
        end
        assign bolt_core[i]=bolts_active[i] && dx>=2 && dx<6 && dy>=2 && dy<6;
        assign bolt_pixel[i]=bolts_active[i] && dx<8 && dy<8 &&
                              (dx>=2 && dx<6 || dy>=2 && dy<6);
    end
    for (i=0;i<=PLAYER_RADAR_SLOT;i=i+1) begin: radar
        wire [9:0] entity_x,entity_y;
        wire active;
        if (i==PLAYER_RADAR_SLOT) begin
            assign entity_x=player_x;
            assign entity_y=player_y;
            assign active=1'b1;
        end else begin
            assign entity_x=mobs_x[10*i+:10];
            assign entity_y=mobs_y[10*i+:10];
            assign active=mobs_active[i];
        end
        reg [5:0] dx,dy;
        always @(posedge clk) begin
            dx<=projected_x[5:0]-6'd22-entity_x[9:4];
            dy<=projected_y[5:0]-6'd2-entity_y[9:4];
        end
        assign radar_pixel[i]=active && dx<3 && dy<3 && (dx==1 || dy==1);
    end
    endgenerate

    reg [9:0] incoming_dx,incoming_dy;
    reg [5:0] radar_spawn_dx,radar_spawn_dy;
    always @(posedge clk) begin
        incoming_dx<=world_x+10'd14-spawn_x;
        incoming_dy<=world_y+10'd14-spawn_y;
        radar_spawn_dx<=projected_x[5:0]-6'd22-spawn_x[9:4];
        radar_spawn_dy<=projected_y[5:0]-6'd2-spawn_y[9:4];
    end
    wire incoming_mark=spawn_preview && incoming_dx<29 && incoming_dy<29 &&
        ((incoming_dx<2 || incoming_dx>=27) && (incoming_dy[2:0]<5) ||
         (incoming_dy<2 || incoming_dy>=27) && (incoming_dx[2:0]<5) ||
         (incoming_dx==14 && incoming_dy>=9 && incoming_dy<=19) ||
         (incoming_dy==14 && incoming_dx>=9 && incoming_dx<=19));
    wire radar_incoming=spawn_preview && radar_spawn_dx<3 && radar_spawn_dy<3;
    wire [4:0] radar_hostile=radar_pixel[BOSS_SLOT:0];
    // One radar pixel per 16 world units. Move the panel clear of the player.
    wire radar_window=y>=257 && y<290 &&
        (radar_on_left ? (x>=21 && x<66) : (x>=341 && x<386));
    wire radar_grid=x[2:0]==0 || y[2:0]==0;
    // Keep the last horizontal pose through a vertical turn. Alternating
    // between up-left and up must not flip the sprite on every key change.
    reg player_left=0;
    always @(posedge clk) begin
        if (mode==0) player_left<=0;
        else if (facing[2] || !facing[1]) player_left<=facing[0];
    end
    reg [15:0] address;
    reg use_sprite, white_sprite;
    always @* begin: select_sprite
        address=0;
        use_sprite=0;
        white_sprite=0;
        if (mode!=0 && arena) begin
            for (integer j=0;j<=BOSS_SLOT;j=j+1) begin
                if (mob_box[j] && (mob_in_shape[j] || j==BOSS_SLOT)) begin
                    address={j==BOSS_SLOT ? 3'd3 : mobs_ranged[j] ? 3'd4 : mobs_fast[j] ? 3'd2 : 3'd1,
                        mobs_pose[j*3+:3],
                        local_y[j*5+:5],local_x[j*5+:5]};
                    use_sprite=1;
                    white_sprite=mobs_flash[j];
                end
            end
        end
        if (mode!=0 && arena && px<32 && py<32) begin
            address={3'd0,player_pose,py[4:0],player_left ? ~px[4:0] : px[4:0]};
            use_sprite=1;
            white_sprite=player_flash;
        end
    end

    reg [11:0] backdrop, overlay;
    reg paint_overlay;
    // Leave the playfield clear even at the upper map edge.
    reg [8:0] boss_bar_fill;
    always @(posedge clk)
        boss_bar_fill <= 9'd110 + ({3'd0,boss_health} << 2) + {3'd0,boss_health};
    wire vertical_road = wx>=248 && wx<392;
    wire cross_road = wy>=168 && wy<280;
    wire on_road = vertical_road || cross_road;
    wire on_lane = (wx>=318 && wx<322 && !cross_road && wy[4:0]<12) ||
                   (wy>=222 && wy<226 && !vertical_road && wx[4:0]<12);
    wire curb=(!cross_road && (wx[9:2]==61 || wx[9:2]==98)) ||
              (!vertical_road && (wy[9:2]==41 || wy[9:2]==70));
    wire zebra=((wx[9:4]==16 || wx[9:4]==23) && wy>=180 && wy<268 && wy[3:0]<8) ||
               ((wy[9:4]==11 || wy[9:4]==16) && wx>=280 && wx<360 && wx[3:0]<8);
    wire map_wall=wx<5 || wx>=FIELD_W-5 || wy<5 || wy>=FIELD_H-5;
    wire hangar_runway=wx>=268 && wx<372;
    wire hangar_aisle=(wy>=97 && wy<141) || (wy>=307 && wy<351);
    wire hangar_stripe=(wx[9:2]==66 || wx[9:2]==93);
    wire hangar_lamp=(wx[9:2]==69 || wx[9:2]==90) && wy[4:0]<6;
    wire hangar_tile=wx[5:0]==0 || wy[5:0]==0;
    wire hangar_bay=wx[5:0]>=6 && wx[5:0]<58 && wy[5:0]>=6 && wy[5:0]<58;
    wire [3:0] slant=wx[3:0]+wy[3:0];
    wire [5:0] bay_sum=wx[5:0]+wy[5:0];
    wire [5:0] bay_diff=wx[5:0]-wy[5:0];
    wire [5:0] center_dist=wx[5] ? ~wx[5:0] : wx[5:0];
    wire [5:0] chevron=wy[5:0]-center_dist;
    wire bay_edge=wx[5:0]==6 || wy[5:0]==6 || wx[5:0]==57 || wy[5:0]==57;
    wire paving=wx[4:0]==0 || wy[4:0]==0;
    wire grate=wx[5:0]>=9 && wx[5:0]<24 && wy[5:0]>=8 && wy[5:0]<19;
    wire street_lamp=(!cross_road && (wx[9:3]==29 || wx[9:3]==50) && wy[5:0]<3) ||
                     (!vertical_road && (wy[9:3]==19 || wy[9:3]==36) && wx[5:0]<3);
    wire player_shadow=py>=25 && py<30 && (px>=9 && px<23 || (py>=26 && py<29 && px>=5 && px<27));
    // Evaluate the ground independently of sprite priority and projectiles.
    reg [11:0] street_color,hangar_color;
    always @* begin
        street_color=on_road ? 12'h123 : 12'h235;
        if (paving) street_color=on_road ? 12'h124 : 12'h134;
        if (!on_road && grate) street_color=wx[1] ? 12'h123 : 12'h245;
        if (curb) street_color=(vertical_road || cross_road) ? 12'h245 : 12'h367;
        if (street_lamp) street_color=12'h4ab;
        if (on_lane) street_color=12'h976;
        if (zebra) street_color=12'h345;
        if (map_wall) street_color=12'h489;

        hangar_color=hangar_runway ? 12'h223 : hangar_aisle ? 12'h334 : 12'h213;
        if (hangar_tile) hangar_color=12'h324;
        if (hangar_bay && !hangar_runway && !hangar_aisle) begin
            hangar_color=12'h324;
            if (bay_sum<3 || bay_diff<3) hangar_color=12'h224;
            if (bay_edge) hangar_color=12'h435;
        end
        if (hangar_runway && center_dist<16 && chevron<5) hangar_color=12'h545;
        if (hangar_stripe) hangar_color=slant[3] ? 12'ha75 : 12'h312;
        if (hangar_lamp) hangar_color=pulse ? 12'hfc9 : 12'hc86;
        if (map_wall) hangar_color=12'h956;
    end
    wire [5:0] diag_x = facing[0] ? 6'd47-gx[5:0] : gx[5:0];
    wire [5:0] diag_y = facing[1] ? 6'd47-gy[5:0] : gy[5:0];
    wire [5:0] diag_band = diag_x-diag_y+6'd2;
    wire weapon_pixel = gx<48 && gy<48 &&
        ((facing==0 && gx>=31 && gx<43 && gy>=21 && gy<25) ||
         (facing==1 && gx>=5 && gx<17 && gy>=21 && gy<25) ||
         (facing==2 && gy>=32 && gy<43 && gx>=22 && gx<26) ||
         (facing==3 && gy>=5 && gy<16 && gx>=22 && gx<26) ||
         (facing[2] && diag_x>=31 && diag_x<40 && diag_band<4));
    wire flash_pixel = gx<48 && gy<48 &&
        ((facing==0 && gx>=43 && gx<47 && gy>=20 && gy<26) ||
         (facing==1 && gx>=1 && gx<5 && gy>=20 && gy<26) ||
         (facing==2 && gy>=43 && gy<47 && gx>=21 && gx<27) ||
         (facing==3 && gy>=1 && gy<5 && gx>=21 && gx<27) ||
         (facing[2] && diag_x>=40 && diag_x<44 && diag_band<5));
    always @* begin
        backdrop=second_stage ? hangar_color : street_color;
        overlay=0;
        paint_overlay=0;
        if (mode!=0 && arena) begin
            if (player_shadow || |shadow_pixel) backdrop=12'h112;
            if (boss_impact_pixel) backdrop=12'hba6;
            if (incoming_mark) begin overlay=pulse ? 12'hfe9 : 12'hfb6; paint_overlay=1; end
            if (|(warning_pixel & mobs_fast)) begin overlay=pulse ? 12'hffe : 12'hfc7; paint_overlay=1; end
            if (|(warning_pixel & mobs_ranged)) begin overlay=pulse ? 12'hfdf : 12'hc8f; paint_overlay=1; end
            if (boss_warn_q && warning_pixel[BOSS_SLOT]) begin
                overlay=pulse ? 12'hf76 : 12'hfc6;
                paint_overlay=1;
            end
            if (weapon_pixel) begin overlay=shotgun_selected ? 12'hca8 : 12'hbcb; paint_overlay=1; end
            if (|shot_pixel) begin overlay=(|shot_core) ? 12'hffe : shotgun_selected ? 12'hfb8 : 12'hfd9; paint_overlay=1; end
            if (|bolt_pixel) begin overlay=(|bolt_core) ? 12'hffe : (|bolt_pixel[2:0]) ? 12'hf65 : 12'he8f; paint_overlay=1; end
            if (muzzle && flash_pixel) begin overlay=12'hff9; paint_overlay=1; end
            if (radar_window) begin
                paint_overlay=1;
                overlay=radar_grid ? 12'h245 : 12'h123;
                if (x[5:0]==21 || x[5:0]==1 || y==257 || y==289) overlay=12'h698;
                if (radar_incoming) overlay=12'hfb6;
                if (|radar_hostile) overlay=12'hf89;
                if (|(radar_hostile & mobs_ranged)) overlay=12'hd9f;
                if (radar_hostile[BOSS_SLOT]) overlay=12'hf74;
                if (radar_pixel[PLAYER_RADAR_SLOT]) overlay=12'h8fc;
            end
        end
    end

    // Match the 7 UI stages, then register RGB and sync together.
    reg [15:0] addr_1;
    reg [11:0] base_1, over_1,base_2,over_2;
    reg spr_1,white_1,overlay_1,vis_1,hs_1,vs_1;
    reg [12:0] sprite_2;
    reg spr_2,white_2,overlay_2,vis_2,hs_2,vs_2;
    reg [11:0] scene_3,scene_4,scene_5;
    reg vis_3,hs_3,vs_3,vis_4,hs_4,vs_4,vis_5,hs_5,vs_5;
    // One or two pips on each side of the health bar indicate the phase.
    wire late_phase = boss_health<=18;
    wire phase_pip = (x>=101 && x<105) || (x>=295 && x<299) ||
                     (late_phase && ((x>=94 && x<98) || (x>=302 && x<306)));
    reg [4:0] bar,fill,pips;
    always @(posedge clk) begin
        addr_1<=address; base_1<=backdrop; over_1<=overlay;
        spr_1<=use_sprite; white_1<=white_sprite;overlay_1<=paint_overlay;
        vis_1<=vis_0; hs_1<=hs_0; vs_1<=vs_0;
        sprite_2<=sprites[addr_1]; base_2<=base_1; over_2<=over_1;
        spr_2<=spr_1; white_2<=white_1; overlay_2<=overlay_1;
        vis_2<=vis_1; hs_2<=hs_1; vs_2<=vs_1;
        vis_3<=vis_2; hs_3<=hs_2; vs_3<=vs_2;
        vis_4<=vis_3; hs_4<=hs_3; vs_4<=vs_3;
        if (overlay_2) scene_3<=over_2;
        else if (spr_2 && sprite_2[12]) scene_3<=white_2 ? 12'hffd : sprite_2[11:0];
        else scene_3<=base_2;
        case (shade)
            1: scene_4<={1'b0,scene_3[11:9],1'b0,scene_3[7:5],1'b0,scene_3[3:1]};
            2: scene_4<={2'b00,scene_3[11:10],2'b00,scene_3[7:6],1'b0,scene_3[3:1]};
            default: scene_4<=scene_3;
        endcase
        bar<={bar[3:0],boss_active && (mode==1 || mode==5) && x>=110 && x<290 && y>=37 && y<41};
        pips<={pips[3:0],boss_active && (mode==1 || mode==5) && phase_pip && y>=36 && y<42};
        fill<={fill[3:0],x<boss_bar_fill};
        scene_5<=scene_4; vis_5<=vis_4; hs_5<=hs_4; vs_5<=vs_4;
        out_hs<=hs_5; out_vs<=vs_5;
        if (!vis_5) rgb<=0;
        else if (ui_opaque) rgb<=ui_color;
        else if (pips[4]) rgb<=late_phase ? 12'hf9b : 12'hf65;
        else if (bar[4]) rgb<=fill[4] ? (boss_warning ? 12'hfd7 : late_phase ? 12'hf49 : 12'hf65) : 12'h555;
        else rgb<=scene_5;
    end
endmodule
