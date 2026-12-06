// ============================================================================
// scene_compositor.v
//
// Compositor 64x64 (RGB444), doble buffer.
// Orden: fondo -> sprites (slot 15 atras, slot 0 adelante) -> swap.
//
// Toda la configuracion va a la copia shadow y entra en la activa solo con
// COMMIT, en el siguiente punto seguro de intercambio de buffers.
//
// Memorias:
//   bg_* : 64x64  = 4096 x 12, direccion {y[5:0], x[5:0]}
//   ast_*: 128x64 = 8192 x 12, direccion {y[5:0], x[6:0]} (dos pantallas 64x64)
//
// Tramas (cfg_data, bits de mayor a menor):
//   ASSET_DATA : slot[28:25] rom[24:12] w[11:6] h[5:0]
//                rom = {ry[5:0], rx[6:0]} origen en la memoria de assets
//   ASSET_POS  : slot[28:25] x[24:18] y[17:11] vis[0]
//   MOVE       : slot[28:25] dx[24:22] dy[21:19]   (con signo, solo shadow)
//   COMMIT     : sin datos
// ============================================================================

module scene_compositor (
    input  wire        clk,
    input  wire        rst,

    input  wire        asd_we,
    input  wire        asp_we,
    input  wire        mov_we,
    input  wire        cmt_we,
    input  wire [31:0] cfg_data,

    input  wire        bg_we,
    input  wire [11:0] bg_waddr,
    input  wire [11:0] bg_wdata,

    input  wire        ast_we,
    input  wire [12:0] ast_waddr,
    input  wire [11:0] ast_wdata,

    input  wire [4:0]  scan_row,
    input  wire [5:0]  scan_col,
    output wire [11:0] pix_top,
    output wire [11:0] pix_bottom,
    input  wire        swap_ok,

    output reg         init_done
);

  localparam [11:0] TRANSP = 12'h203;   // pixel de asset que no se dibuja

  localparam [2:0] S_BG_WAIT  = 3'd0,
                   S_BG_USE   = 3'd1,
                   S_SP_SETUP = 3'd2,
                   S_SP_WAIT  = 3'd3,
                   S_SP_USE   = 3'd4,
                   S_SWAP     = 3'd5;

  // -----------------------------------------------------
  // Configuracion shadow (la escribe la CPU)
  // -----------------------------------------------------
  reg        sh_vis [0:15];
  reg [6:0]  sh_x   [0:15];
  reg [6:0]  sh_y   [0:15];
  reg [12:0] sh_rom [0:15];   // {ry[5:0], rx[6:0]}
  reg [5:0]  sh_w   [0:15];
  reg [5:0]  sh_h   [0:15];

  // -----------------------------------------------------
  // Configuracion activa (la que se dibuja)
  // -----------------------------------------------------
  reg        act_vis [0:15];
  reg [6:0]  act_x   [0:15];
  reg [6:0]  act_y   [0:15];
  reg [12:0] act_rom [0:15];
  reg [5:0]  act_w   [0:15];
  reg [5:0]  act_h   [0:15];

  // -----------------------------------------------------
  // Estado de render
  // -----------------------------------------------------
  reg [2:0]  state;
  reg        commit_pending;
  reg        front_sel;
  reg [11:0] p;               // pixel de fondo: {y[5:0], x[5:0]}
  reg [3:0]  spr_s;           // slot de sprite actual (15 -> 0)
  reg [5:0]  spr_ry;
  reg [6:0]  spr_rx;
  reg [6:0]  spr_x, spr_y;
  reg [5:0]  spr_col, spr_row, spr_wm1, spr_hm1;
  integer    k;

  // -----------------------------------------------------
  // Memorias de fondo y assets (dual-port)
  // -----------------------------------------------------
  wire [11:0] bg_rdata;
  wire [11:0] ast_rdata;
  wire [12:0] ast_raddr = {spr_ry + spr_row, spr_rx + spr_col};

  dpram #(.AW(12), .DW(12)) u_bg (
      .clk(clk),
      .we_a(bg_we), .addr_a(bg_waddr), .din_a(bg_wdata),
      .addr_b(p),   .dout_b(bg_rdata)
  );

  dpram #(.AW(13), .DW(12)) u_ast (
      .clk(clk),
      .we_a(ast_we), .addr_a(ast_waddr), .din_a(ast_wdata),
      .addr_b(ast_raddr), .dout_b(ast_rdata)
  );

  // -----------------------------------------------------
  // Escritura al framebuffer trasero (segun estado)
  // -----------------------------------------------------
  wire [11:0] sx = 12'd0;   // placeholder eliminado abajo
  reg         w_en;
  reg [11:0]  w_idx;
  reg [11:0]  w_dat;

  wire [7:0]  sx8     = {spr_x[6], spr_x} + {2'b00, spr_col};
  wire [7:0]  sy8     = {spr_y[6], spr_y} + {2'b00, spr_row};
  wire        spr_in  = (sx8[7:6] == 2'b00) && (sy8[7:6] == 2'b00);
  wire [11:0] spr_dst = {sy8[5:0], sx8[5:0]};

  always @* begin
    w_en  = 1'b0;
    w_idx = p;
    w_dat = 12'd0;
    case (state)
      S_BG_USE: begin
        w_en  = 1'b1;
        w_idx = p;
        w_dat = bg_rdata;
      end
      S_SP_USE: begin
        w_en  = spr_in && (ast_rdata != TRANSP);
        w_idx = spr_dst;
        w_dat = ast_rdata;
      end
      default: ;
    endcase
  end

  // -----------------------------------------------------
  // Framebuffers: A/B x superior/inferior
  // -----------------------------------------------------
  wire back = ~front_sel;

  wire we_a_top = w_en & ~back & ~w_idx[11];
  wire we_a_bot = w_en & ~back &  w_idx[11];
  wire we_b_top = w_en &  back & ~w_idx[11];
  wire we_b_bot = w_en &  back &  w_idx[11];

  wire [10:0] rd_addr = {scan_row, scan_col};
  wire [11:0] rd_a_top, rd_a_bot, rd_b_top, rd_b_bot;

  dpram #(.AW(11), .DW(12)) u_fa_top (
      .clk(clk), .we_a(we_a_top), .addr_a(w_idx[10:0]), .din_a(w_dat),
      .addr_b(rd_addr), .dout_b(rd_a_top));
  dpram #(.AW(11), .DW(12)) u_fa_bot (
      .clk(clk), .we_a(we_a_bot), .addr_a(w_idx[10:0]), .din_a(w_dat),
      .addr_b(rd_addr), .dout_b(rd_a_bot));
  dpram #(.AW(11), .DW(12)) u_fb_top (
      .clk(clk), .we_a(we_b_top), .addr_a(w_idx[10:0]), .din_a(w_dat),
      .addr_b(rd_addr), .dout_b(rd_b_top));
  dpram #(.AW(11), .DW(12)) u_fb_bot (
      .clk(clk), .we_a(we_b_bot), .addr_a(w_idx[10:0]), .din_a(w_dat),
      .addr_b(rd_addr), .dout_b(rd_b_bot));

  reg sel_d;
  always @(posedge clk) sel_d <= front_sel;

  assign pix_top    = sel_d ? rd_b_top : rd_a_top;
  assign pix_bottom = sel_d ? rd_b_bot : rd_a_bot;

  // -----------------------------------------------------
  // Decodificacion de tramas
  // -----------------------------------------------------
  wire [3:0] cf_slot = cfg_data[28:25];
  wire [6:0] mv_dx   = {{4{cfg_data[24]}}, cfg_data[24:22]};
  wire [6:0] mv_dy   = {{4{cfg_data[21]}}, cfg_data[21:19]};

  task next_slot;
    begin
      if (spr_s == 4'd0) state <= S_SWAP;
      else begin
        spr_s <= spr_s - 4'd1;
        state <= S_SP_SETUP;
      end
    end
  endtask

  // -----------------------------------------------------
  // Control
  // -----------------------------------------------------
  always @(posedge clk) begin
    if (rst) begin
      for (k = 0; k < 16; k = k + 1) begin
        sh_vis[k] <= 1'b0;  sh_x[k] <= 7'd0;  sh_y[k] <= 7'd0;
        sh_rom[k] <= 13'd0; sh_w[k] <= 6'd0;  sh_h[k] <= 6'd0;

        act_vis[k] <= 1'b0; act_x[k] <= 7'd0; act_y[k] <= 7'd0;
        act_rom[k] <= 13'd0; act_w[k] <= 6'd0; act_h[k] <= 6'd0;
      end
      state          <= S_BG_WAIT;
      commit_pending <= 1'b0;
      front_sel      <= 1'b0;
      init_done      <= 1'b0;
      p              <= 12'd0;
      spr_s          <= 4'd0;
    end else begin

      // ---------- Configuracion (solo shadow) ----------
      if (asd_we) begin
        sh_rom[cf_slot] <= cfg_data[24:12];
        sh_w  [cf_slot] <= cfg_data[11:6];
        sh_h  [cf_slot] <= cfg_data[5:0];
      end
      if (asp_we) begin
        sh_x  [cf_slot] <= cfg_data[24:18];
        sh_y  [cf_slot] <= cfg_data[17:11];
        sh_vis[cf_slot] <= cfg_data[0];
      end
      if (mov_we) begin
        sh_x[cf_slot] <= sh_x[cf_slot] + mv_dx;
        sh_y[cf_slot] <= sh_y[cf_slot] + mv_dy;
      end

      // ---------- Render ----------
      case (state)

        S_BG_WAIT: state <= S_BG_USE;

        S_BG_USE: begin
          if (p == 12'd4095) begin
            p     <= 12'd0;
            spr_s <= 4'd15;
            state <= S_SP_SETUP;
          end else begin
            p     <= p + 12'd1;
            state <= S_BG_WAIT;
          end
        end

        S_SP_SETUP: begin
          if (act_vis[spr_s] && (act_w[spr_s] != 0) && (act_h[spr_s] != 0)) begin
            spr_x   <= act_x[spr_s];
            spr_y   <= act_y[spr_s];
            spr_ry  <= act_rom[spr_s][12:7];
            spr_rx  <= act_rom[spr_s][6:0];
            spr_col <= 6'd0;
            spr_row <= 6'd0;
            spr_wm1 <= act_w[spr_s] - 6'd1;
            spr_hm1 <= act_h[spr_s] - 6'd1;
            state   <= S_SP_WAIT;
          end else begin
            next_slot;
          end
        end

        S_SP_WAIT: state <= S_SP_USE;

        S_SP_USE: begin
          if (spr_col == spr_wm1) begin
            spr_col <= 6'd0;
            spr_row <= spr_row + 6'd1;
          end else begin
            spr_col <= spr_col + 6'd1;
          end

          if ((spr_col == spr_wm1) && (spr_row == spr_hm1)) next_slot;
          else state <= S_SP_WAIT;
        end

        // Punto seguro: intercambio de buffers y COMMIT pendiente.
        S_SWAP: begin
          if (swap_ok) begin
            front_sel <= ~front_sel;
            init_done <= 1'b1;
            state     <= S_BG_WAIT;

            if (commit_pending) begin
              commit_pending <= 1'b0;
              for (k = 0; k < 16; k = k + 1) begin
                act_vis[k] <= sh_vis[k];
                act_x[k]   <= sh_x[k];
                act_y[k]   <= sh_y[k];
                act_rom[k] <= sh_rom[k];
                act_w[k]   <= sh_w[k];
                act_h[k]   <= sh_h[k];
              end
            end
          end
        end

        default: state <= S_BG_WAIT;

      endcase

      if (cmt_we) commit_pending <= 1'b1;
    end
  end

endmodule
