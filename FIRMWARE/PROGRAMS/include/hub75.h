#ifndef HUB75_H
#define HUB75_H

#include "../../LIBFEMTORV32/femtorv32.h"
#include <stdint.h>

typedef enum {
  BTN_A = 1,
  BTN_B,
  BTN_RIGHT,
  BTN_LEFT,
  BTN_UP,
  BTN_DOWN
} Buttons;

#define LAYER_BG 0U
#define LAYER_SPRITE 1U

#define COLOR_BLACK 0x000
#define COLOR_WHITE 0xFFF
#define COLOR_RED 0xF00
#define COLOR_GREEN 0x0F0
#define COLOR_BLUE 0x00F
#define COLOR_YELLOW 0xFF0
#define COLOR_CYAN 0x0FF
#define TRANSPARENT 0xF0F

#define IO_HUB75_MEM_BIT        12   // memoria bg (bit31=0) / ast (bit31=1)
#define IO_HUB75_COMMIT_BIT     11   // COMMIT (sin datos)
#define IO_HUB75_ASSET_DATA_BIT 13   // ASSET_DATA
#define IO_HUB75_ASSET_POS_BIT  14   // ASSET_POS
#define IO_HUB75_MOVE_BIT       15   // MOVE
#define IO_HUB75_TEXT_BIT       16   // TEXT
#define IO_HUB75_TEXT_COL_BIT   10   // TEXT_COL

#define HUB75_WRITE(bit, value) (IO_OUT_BIT((bit), (value)))

enum SCREEN { WATING, GAMES_MENU, MODE_SELECTOR, PAUSE, GAME_OVER, GAME };
enum SCREEN screen = WATING;

enum GAME { ROADF, TETRIS, BREAKOUT, SNAKE, SPACE_INVADERS, PONG };

typedef enum { SINGLE = 0, MULTI, LOCAL, NUM_MODES } GameMode;

enum GAME_STATUS {
  GAME_OK = 0,
  GAME_DIRTY = 1,
  GAME_EXIT_MODE = -1,
  GAME_REQ_PAUSE = 2,
  GAME_REQ_OVER = 3
};

typedef struct {
  void (*init)(GameMode mode);
  int (*input)(int key);
  int (*tick)(void);
  void (*render)(void);
  void (*draw_mode_bg)(void);
  void (*draw_pause)(void);
  void (*draw_over)(void);
} GameOps;

static inline void hub75_draw_pixel(uint32_t layer, uint8_t x, uint8_t y,
                                    uint32_t color) {
  if (x >= 64 || y >= 64)
    return;
  uint32_t word =
      (layer << 30) | ((uint32_t)y << 24) | ((uint32_t)x << 18) | color;
  IO_IN(IO_HUB75) = word;
}

static inline void fill_rect(uint32_t layer, int x0, int y0, int w, int h,
                             uint32_t color) {
  for (int y = y0; y < y0 + h; y++)
    for (int x = x0; x < x0 + w; x++)
      hub75_draw_pixel(layer, x, y, color);
}

static inline void cleanLayer(uint32_t layer) {
  fill_rect(layer, 0, 0, 64, 64, 0xF0F);
}

static void clearLayers(void) {
  cleanLayer(LAYER_BG);
  cleanLayer(LAYER_SPRITE);
}

static inline void draw_asset(uint32_t layer, int x0, int y0, int w, int h,
                              const uint16_t *asset) {
  int index = 0;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      uint32_t px_x = x0 + x;
      uint32_t px_y = y0 + y;
      if (px_x < 64 && px_y < 64) {
        hub75_draw_pixel(layer, px_x, px_y, asset[y * w + x]);
      }
      index++;
    }
  }
}

static inline void draw_background(const uint16_t *asset) {
  draw_asset(LAYER_BG, 0, 0, 64, 64, asset);
}

static inline void move_sprite(int x_prev, int y_prev, int x_new, int y_new,
                               int w, int h, const uint16_t *asset) {
  fill_rect(LAYER_SPRITE, x_prev, y_prev, w, h, 0xF0F);
  draw_asset(LAYER_SPRITE, x_new, y_new, w, h, asset);
}

// Pixel de fondo: 64x64. addr = {y[5:0], x[5:0]}.
static inline void hub75_mem_bg(uint8_t x, uint8_t y, uint16_t rgb444) {
  uint32_t addr = ((uint32_t)(y & 0x3F) << 6) | (x & 0x3F);
  uint32_t word = ((addr & 0xFFF) << 16) | (rgb444 & 0xFFF);   // bit31 = 0
  HUB75_WRITE(IO_HUB75_MEM_BIT, word);
}

// Pixel de assets: 128x64 (dos pantallas). addr = {y[5:0], x[6:0]}.
static inline void hub75_mem_ast(uint8_t x, uint8_t y, uint16_t rgb444) {
  uint32_t addr = ((uint32_t)(y & 0x3F) << 7) | (x & 0x7F);
  uint32_t word = (1u << 31) | ((addr & 0x1FFF) << 16) | (rgb444 & 0xFFF);
  HUB75_WRITE(IO_HUB75_MEM_BIT, word);
}

// Escribe un bloque w x h desde un array RGB444 en la memoria de assets.
static inline void hub75_mem_ast_block(uint8_t x0, uint8_t y0, uint8_t w,
                                       uint8_t h, const uint16_t *pixels) {
  for (uint8_t y = 0; y < h; y++)
    for (uint8_t x = 0; x < w; x++)
      hub75_mem_ast(x0 + x, y0 + y, pixels[y * w + x]);
}

// ---------------------------------------------------------------------------
// Tramas de configuracion (shadow). Ver formato en scene_compositor.v.
// ---------------------------------------------------------------------------

// ASSET_DATA: slot[28:25] rom[24:12] w[11:6] h[5:0]
// rom = {ry[5:0], rx[6:0]}: origen del asset en la memoria de assets.
static inline void hub75_asset_data(uint8_t slot, uint16_t rom_ry,
                                    uint16_t rom_rx, uint8_t w, uint8_t h) {
  uint32_t rom = ((rom_ry & 0x3F) << 7) | (rom_rx & 0x7F);
  uint32_t word = ((slot & 0xF) << 25) | (rom << 12) |
                  ((w & 0x3F) << 6) | (h & 0x3F);
  HUB75_WRITE(IO_HUB75_ASSET_DATA_BIT, word);
}

// ASSET_POS: slot[28:25] x[24:18] y[17:11] vis[0]
static inline void hub75_asset_pos(uint8_t slot, uint8_t x, uint8_t y,
                                   uint8_t visible) {
  uint32_t word = ((slot & 0xF) << 25) | ((x & 0x7F) << 18) |
                  ((y & 0x7F) << 11) | (visible ? 1u : 0u);
  HUB75_WRITE(IO_HUB75_ASSET_POS_BIT, word);
}

// MOVE: slot[28:25] dx[24:22] dy[21:19]   (dx, dy con signo, -4..3)
static inline void hub75_move_sprite(uint8_t slot, int8_t dx, int8_t dy) {
  uint32_t word = ((uint32_t)(slot & 0xF) << 25) |
                  (((uint32_t)dx & 0x7) << 22) |
                  (((uint32_t)dy & 0x7) << 19);
  HUB75_WRITE(IO_HUB75_MOVE_BIT, word);
}

// TEXT: x[25:19] y[18:12] chr[11:4] vis[0]
static inline void hub75_text_char(uint8_t x, uint8_t y, char c,
                                   uint8_t visible) {
  uint32_t word = ((uint32_t)(x & 0x7F) << 19) | ((uint32_t)(y & 0x7F) << 12) |
                  ((uint32_t)(uint8_t)c << 4) | (visible ? 1u : 0u);
  HUB75_WRITE(IO_HUB75_TEXT_BIT, word);
}

// Imprime un string de caracteres 8x8 desde (x,y), avanzando 8 pixeles.
// Solo usa caracteres visibles; los saltos de linea no se tratan.
static inline void hub75_text(uint8_t x, uint8_t y, const char *s) {
  for (uint8_t i = 0; s[i] != '\0'; i++) {
    hub75_text_char((uint8_t)(x + 8 * i), y, s[i], 1);
  }
}

// ---------------------------------------------------------------------------
// COMMIT: aplica la configuracion shadow en el siguiente punto seguro.
// ---------------------------------------------------------------------------
static inline void hub75_commit(void) {
  HUB75_WRITE(IO_HUB75_COMMIT_BIT, 0);
}

#endif

