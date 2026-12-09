`timescale 1ns/1ps
module riot_display (
    input wire clk,
    input wire [8:0] screen_x,screen_y,
    input wire visible, hs,vs,
    input wire [2:0] mode, facing,
    input wire [9:0] player_x,player_y,
    input wire [2:0] player_pose,
    input wire [2:0] hearts,
    input wire [3:0] seconds_tens,seconds_ones,score_tens,score_ones,
    input wire player_flash,muzzle,boss_active,boss_warning,
    input wire [4:0] boss_health,boss_drop,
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

    function in_rect;
        input [8:0] px,py;
        input integer l,t,r,b;
        begin in_rect = px>=l && px<r && py>=t && py<b; end
    endfunction

    wire arena = y>=36;
    wire [9:0] px = wx + 10'd16 - player_x;
    wire [9:0] py = wy + 10'd16 - player_y;
    wire [4:0] mob_box;
    wire [4:0] mob_in_shape;
    wire [24:0] local_x, local_y;
    wire [11:0] shot_pixel;
    wire [6:0] bolt_pixel;
    wire [4:0] warning_pixel;
    wire [5:0] radar_pixel;
    wire boss_impact_pixel;
    // Both positions share the same low six bits, so the radar dots use
    // one coordinate calculation whether the panel is on the right or left.
    wire radar_on_left=player_x>=556 && player_y>=392;
    genvar i;
    generate for (i=0;i<=BOSS_SLOT;i=i+1) begin: boxes
        reg [9:0] dx,dy;
        wire [9:0] drop = i==BOSS_SLOT ? {5'd0,boss_drop} : 10'd0;
        wire [9:0] sprite_y = dy+drop;
        always @(posedge clk) begin
            dx<=world_x+10'd16-mobs_x[10*i+:10];
            dy<=world_y+10'd16-mobs_y[10*i+:10];
        end
        // Trim the transparent perimeter so adjacent mobs remain readable.
        assign mob_box[i]=mobs_active[i] && dx<32 && sprite_y<32;
        assign mob_in_shape[i] = dx>=4 && dx<28 && dy>=3 && dy<29;
        assign warning_pixel[i] = mobs_warning[i] && dx<32 && dy<32 &&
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
        assign shot_pixel[i]=shots_active[i] && dx<6 && dy<6;
    end
    for (i=0;i<7;i=i+1) begin: enemy_shots
        reg [9:0] dx,dy;
        always @(posedge clk) begin
            dx<=world_x+10'd4-bolts_x[10*i+:10];
            dy<=world_y+10'd4-bolts_y[10*i+:10];
        end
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
    reg [15:0] address;
    reg use_sprite, white_sprite;
    always @* begin: select_sprite
        address=0;
        use_sprite=0;
        white_sprite=0;
        if (mode==1 && arena) begin
            for (integer j=0;j<=BOSS_SLOT;j=j+1) begin
                if (mob_box[j] && (mob_in_shape[j] || j==BOSS_SLOT)) begin
                    address={j==BOSS_SLOT ? 3'd3 : mobs_ranged[j] ? 3'd4 : mobs_fast[j] ? 3'd2 : 3'd1,
                        mobs_pose[j*3+:3],
                        local_y[j*5+:5],local_x[j*5+:5]};
                    use_sprite=1;
                    white_sprite=mobs_flash[j] || (j==BOSS_SLOT && boss_warning && x[1]);
                end
            end
        end
        if (mode==1 && arena && px<32 && py<32) begin
            address={3'd0,player_pose,py[4:0],(facing==1 || facing[2] && facing[0]) ? ~px[4:0] : px[4:0]};
            use_sprite=1;
            white_sprite=player_flash;
        end else if (mode==0 && in_rect(x,y,184,150,216,182)) begin
            address={6'd0,(y[4:0]-5'd22),(x[4:0]-5'd24)};
            use_sprite=1;
        end
    end

    function [34:0] glyph;
        input [7:0] ch;
        begin
            case (ch)
                "A":glyph={5'b01110,5'b10001,5'b10001,5'b11111,5'b10001,5'b10001,5'b10001};
                "C":glyph={5'b01111,5'b10000,5'b10000,5'b10000,5'b10000,5'b10000,5'b01111};
                "D":glyph={5'b11110,5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b11110};
                "E":glyph={5'b11111,5'b10000,5'b10000,5'b11110,5'b10000,5'b10000,5'b11111};
                "B":glyph={5'b11110,5'b10001,5'b10001,5'b11110,5'b10001,5'b10001,5'b11110};
                "F":glyph={5'b11111,5'b10000,5'b10000,5'b11110,5'b10000,5'b10000,5'b10000};
                "G":glyph={5'b01111,5'b10000,5'b10000,5'b10111,5'b10001,5'b10001,5'b01111};
                "H":glyph={5'b10001,5'b10001,5'b10001,5'b11111,5'b10001,5'b10001,5'b10001};
                "I":glyph={5'b01110,5'b00100,5'b00100,5'b00100,5'b00100,5'b00100,5'b01110};
                "L":glyph={5'b10000,5'b10000,5'b10000,5'b10000,5'b10000,5'b10000,5'b11111};
                "M":glyph={5'b10001,5'b11011,5'b10101,5'b10101,5'b10001,5'b10001,5'b10001};
                "N":glyph={5'b10001,5'b11001,5'b10101,5'b10011,5'b10001,5'b10001,5'b10001};
                "O":glyph={5'b01110,5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b01110};
                "P":glyph={5'b11110,5'b10001,5'b10001,5'b11110,5'b10000,5'b10000,5'b10000};
                "R":glyph={5'b11110,5'b10001,5'b10001,5'b11110,5'b10100,5'b10010,5'b10001};
                "S":glyph={5'b01111,5'b10000,5'b10000,5'b01110,5'b00001,5'b00001,5'b11110};
                "T":glyph={5'b11111,5'b00100,5'b00100,5'b00100,5'b00100,5'b00100,5'b00100};
                "U":glyph={5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b01110};
                "V":glyph={5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b01010,5'b00100};
                "W":glyph={5'b10001,5'b10001,5'b10001,5'b10101,5'b10101,5'b11011,5'b10001};
                "Y":glyph={5'b10001,5'b10001,5'b01010,5'b00100,5'b00100,5'b00100,5'b00100};
                "0":glyph={5'b01110,5'b10001,5'b10011,5'b10101,5'b11001,5'b10001,5'b01110};
                "1":glyph={5'b00100,5'b01100,5'b00100,5'b00100,5'b00100,5'b00100,5'b01110};
                "2":glyph={5'b01110,5'b10001,5'b00001,5'b00110,5'b01000,5'b10000,5'b11111};
                "3":glyph={5'b11110,5'b00001,5'b00001,5'b01110,5'b00001,5'b00001,5'b11110};
                "4":glyph={5'b00010,5'b00110,5'b01010,5'b10010,5'b11111,5'b00010,5'b00010};
                "5":glyph={5'b11111,5'b10000,5'b10000,5'b11110,5'b00001,5'b00001,5'b11110};
                "6":glyph={5'b01110,5'b10000,5'b10000,5'b11110,5'b10001,5'b10001,5'b01110};
                "7":glyph={5'b11111,5'b00001,5'b00010,5'b00100,5'b01000,5'b01000,5'b01000};
                "8":glyph={5'b01110,5'b10001,5'b10001,5'b01110,5'b10001,5'b10001,5'b01110};
                "9":glyph={5'b01110,5'b10001,5'b10001,5'b01111,5'b00001,5'b00001,5'b01110};
                default:glyph=0;
            endcase
        end
    endfunction

    reg [7:0] character;
    reg [2:0] glyph_x,glyph_y;
    reg [8:0] tx;
    reg [8:0] ty;
    reg [127:0] message;
    reg [11:0] text_color;
    wire upgrade = mode==4;
    wire [2:0] card_offer = y<147 ? offer_left : y<185 ? offer_center : offer_right;
    wire [8:0] card_top = y<147 ? 9'd110 : y<185 ? 9'd148 : 9'd186;
    wire [8:0] card_y = y-card_top;
    wire card = upgrade && card_offer!=7 && x>=88 && x<312 && y>=110 && y<223 && card_y<33;
    wire [11:0] card_ink = y<147 ? 12'hfb8 : y<185 ? 12'h9df : 12'hbfa;
    function [79:0] upgrade_label;
        input [2:0] offer;
        begin
            case (offer)
                0: upgrade_label="DAMAGE    ";
                1: upgrade_label="FIRE RATE ";
                2: upgrade_label="TRIPLE    ";
                3: upgrade_label="MOVE SPEED";
                4: upgrade_label="HEAL      ";
                5: upgrade_label="RANGE     ";
                default: upgrade_label=0;
            endcase
        end
    endfunction
    always @* begin
        message=0;
        tx=0; ty=0; glyph_x=7; glyph_y=7;
        text_color=12'hde9;
        if (mode==0 && in_rect(x,y,128,88,256,116)) begin
            message="RIOT    ";
            tx=x-128; ty=y-88;
            glyph_x=tx[4:2]; glyph_y=ty[4:2];
            text_color=12'hfd8;
            character=message[({5'd0,~tx[7:5]}<<3)+:8];
        end else if ((mode==2 || mode==3) && in_rect(x,y,112,108,272,136)) begin
            message=mode==2 ? "CLEAR   " : " DOWN   ";
            tx=x-112; ty=y-108;
            glyph_x=tx[4:2]; glyph_y=ty[4:2];
            text_color=mode==2 ? 12'hbd9 : 12'hf98;
            character=message[({5'd0,~tx[7:5]}<<3)+:8];
        end else if (mode!=1 && !upgrade && in_rect(x,y,82,221,338,235)) begin
            message="  PRESS START   ";
            tx=x-82; ty=y-221;
            glyph_x=tx[3:1]; glyph_y=ty[3:1];
            character=message[({4'd0,~tx[7:4]}<<3)+:8];
        end else if (in_rect(x,y,186,10,218,24)) begin
            character=x<202 ? ("0"+seconds_tens) : ("0"+seconds_ones);
            tx=x-186; ty=y-10;
            glyph_x=tx[3:1]; glyph_y=ty[3:1];
            text_color=12'hfec;
        end else if (in_rect(x,y,352,10,384,24)) begin
            character=x<368 ? ("0"+score_tens) : ("0"+score_ones);
            glyph_x=x[3:1];
            ty=y-10;
            glyph_y=ty[3:1];
            text_color=12'hfd8;
        end else if (in_rect(x,y,272,10,320,24)) begin
            glyph_x=x[3:1];
            ty=y-10;
            glyph_y=ty[3:1];
            character=x<288 ? "L" : x<304 ? "V" : "0"+level;
            text_color=12'h9df;
        end else if (mode==1 && boss_entering && in_rect(x,y,168,49,232,63)) begin
            message="            BOSS";
            tx=x-168; ty=y-49;
            glyph_x=tx[3:1]; glyph_y=ty[3:1];
            text_color=12'hfec;
            character=message[({4'd0,~tx[7:4]}<<3)+:8];
        end else if (upgrade && in_rect(x,y,72,74,328,102)) begin
            message="        LEVEL UP";
            tx=x-72; ty=y-74;
            glyph_x=tx[4:2]; glyph_y=ty[4:2];
            text_color=12'hfec;
            character=message[({5'd0,~tx[7:5]}<<3)+:8];
        end else if (card && card_y>=9 && card_y<23 && x>=104 && x<280) begin
            message={48'd0,upgrade_label(card_offer)};
            tx=x-120;
            ty=card_y-9;
            glyph_x=x[3:1]-3'd4;
            glyph_y=ty[3:1];
            if (x<120) character=y<147 ? "1" : y<185 ? "2" : "3";
            else begin
                glyph_x=tx[3:1];
                character=message[({4'd0,(4'd9-tx[7:4])}<<3)+:8];
            end
            text_color=card_ink;
        end else character=0;
    end

    reg [11:0] backdrop, overlay;
    reg paint_overlay;
    wire vertical_road = wx>=248 && wx<392;
    wire cross_road = wy>=168 && wy<280;
    wire on_road = vertical_road || cross_road;
    wire on_lane = (wx>=318 && wx<322 && !cross_road && wy[4:0]<12) ||
                   (wy>=222 && wy<226 && !vertical_road && wx[4:0]<12);
    wire pavement_line=wx==247 || wx==392 || wy==167 || wy==280;
    wire map_wall=wx<5 || wx>=FIELD_W-5 || wy<5 || wy>=FIELD_H-5;
    wire [8:0] hdist = x-9'd16;
    wire [2:0] heart_slot = hdist[6:4];
    wire [3:0] heart_x = hdist[3:0];
    wire [3:0] heart_y = y[3:0]-4'd10;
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
        backdrop=12'h123;
        overlay=0;
        paint_overlay=0;
        if (arena) begin
            backdrop=on_road ? 12'h234 : 12'h345;
            if (wx[4:0]==0 || wy[4:0]==0) backdrop=on_road?12'h233:12'h344;
            if (pavement_line && !(vertical_road && cross_road)) backdrop=12'h456;
            if (on_lane) backdrop=12'h575;
            if (!on_road && wx[5:0]<8 && wy[5:0]<12) backdrop=12'h465;
            if (map_wall) backdrop=12'h687;
        end
        if (mode!=1 && !upgrade && in_rect(x,y,62,76,338,245)) begin
            backdrop=12'h134;
            if (x==62 || x==337 || y==76 || y==244) backdrop=12'h687;
            else if (y==81 || y==239) backdrop=12'h356;
        end
        if (x>=16 && x<96 && y>=10 && y<22 &&
            ((heart_y<3 && ((heart_x>=2 && heart_x<5)||(heart_x>=7 && heart_x<10))) ||
             (heart_y>=3 && heart_y<6 && heart_x>=1 && heart_x<11) ||
             (heart_y>=6 && heart_y<10 && heart_x>=heart_y-4 && heart_x<16-heart_y))) begin
            backdrop=heart_slot<hearts ? 12'he8a : 12'h456;
        end
        if (y==32) backdrop=12'h465;
        if (x>=104 && x<168 && y>=13 && y<19) begin
            backdrop=12'h345;
            if (level==7 || x<9'd104+{3'd0,experience,2'b00}) backdrop=12'h8ce;
            else if (x<9'd104+{3'd0,experience_goal,2'b00}) backdrop=12'h567;
        end
        if (upgrade && in_rect(x,y,62,64,338,238)) begin
            backdrop=12'h123;
            if (x==62 || x==337 || y==64 || y==237) backdrop=12'h698;
            else if (card) backdrop=x==88 ? card_ink : 12'h245;
        end
        if (boss_active && x>=104 && x<296 && y>=37 && y<41) begin
            backdrop=12'h555;
            if (x < 9'd104 + {1'b0,boss_health,3'd0}) backdrop=boss_warning ? 12'hfd7 : 12'hc76;
        end
        if (mode==1 && arena) begin
            if (boss_impact_pixel) backdrop=12'hba6;
            if (incoming_mark) begin overlay=12'hfb6; paint_overlay=1; end
            if (|(warning_pixel & mobs_fast)) begin overlay=12'hfc7; paint_overlay=1; end
            if (|(warning_pixel & mobs_ranged)) begin overlay=12'hc8f; paint_overlay=1; end
            if (weapon_pixel) begin overlay=12'hbcb; paint_overlay=1; end
            if (|(shot_pixel)) begin overlay=12'hfd9; paint_overlay=1; end
            if (|(bolt_pixel[6:3])) begin overlay=12'he9f; paint_overlay=1; end
            if (|(bolt_pixel[2:0])) begin overlay=12'hf86; paint_overlay=1; end
            if (muzzle && flash_pixel) begin overlay=12'hff9; paint_overlay=1; end
            if (boss_entering && in_rect(x,y,152,44,248,67)) begin
                overlay=(y==44 || y==66) ? 12'hc76 : 12'h223;
                paint_overlay=1;
            end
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

    // Pipeline coordinates, ROM pixels and all visibility/sync signals together.
    reg [15:0] addr_1;
    reg [11:0] base_1, over_1, ink_1;
    reg [7:0] ch_1;
    reg [2:0] cx_1,cy_1;
    reg spr_1,white_1,overlay_1,vis_1,hs_1,vs_1;
    reg [11:0] base_2, over_2, ink_2;
    reg [12:0] sprite_2;
    reg [34:0] char_2;
    reg [5:0] char_bit_2;
    reg char_ok_2,spr_2,white_2,overlay_2,vis_2,hs_2,vs_2;
    always @(posedge clk) begin
        addr_1<=address; base_1<=backdrop; over_1<=overlay;
        ch_1<=character; cx_1<=glyph_x; cy_1<=glyph_y; ink_1<=text_color;
        spr_1<=use_sprite; white_1<=white_sprite;overlay_1<=paint_overlay;
        vis_1<=vis_0; hs_1<=hs_0; vs_1<=vs_0;

        sprite_2<=sprites[addr_1]; base_2<=base_1; over_2<=over_1;
        char_2<=glyph(ch_1); char_bit_2<=6'd34 - {3'd0,cy_1,2'b00} - cy_1 - cx_1;
        char_ok_2<=cx_1<5 && cy_1<7; ink_2<=ink_1;
        spr_2<=spr_1; white_2<=white_1; overlay_2<=overlay_1;
        vis_2<=vis_1; hs_2<=hs_1; vs_2<=vs_1;

        out_hs<=hs_2; out_vs<=vs_2;
        if (!vis_2) rgb<=0;
        else if (char_ok_2 && char_2[char_bit_2]) rgb<=ink_2;
        else if (overlay_2) rgb<=over_2;
        else if (spr_2 && sprite_2[12]) rgb<=white_2 ? 12'hffd : sprite_2[11:0];
        else rgb<=base_2;
    end
endmodule
