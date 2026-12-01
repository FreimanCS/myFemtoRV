#include "../include/hub75.h"
#include "../tetris_assets.h"
#include "tetris_logic.h"
#include "tetris_logic.c"

#define TETRIS_CELL 3
#define TETRIS_BOARD_X 1
#define TETRIS_BOARD_Y 2
#define TETRIS_PANEL_X 34
#define TETRIS_TICK_MS 20

static EstadoTetris tetris;
static uint8_t pending_move;
static uint8_t pending_rotate;
static uint8_t pending_drop;
static uint8_t tetris_paused;
static uint64_t next_tick;

static const uint16_t *const block_assets[TETRIS_PIEZAS] = {
    BloqueI, BloqueO, BloqueT, BloqueS, BloqueZ, BloqueJ, BloqueL};

static const uint8_t digit_font[10][5] = {
    {7, 5, 5, 5, 7}, {2, 6, 2, 2, 7}, {7, 1, 7, 4, 7},
    {7, 1, 7, 1, 7}, {5, 5, 7, 1, 1}, {7, 4, 7, 1, 7},
    {7, 4, 7, 5, 7}, {7, 1, 1, 1, 1}, {7, 5, 7, 5, 7},
    {7, 5, 7, 1, 7}};

static void draw_digit(int x, int y, int digit, uint32_t color) {
  int row, col;
  for (row = 0; row < 5; row++)
    for (col = 0; col < 3; col++)
      if (digit_font[digit][row] & (1 << (2 - col)))
        hub75_draw_pixel(LAYER_SPRITE, x + col, y + row, color);
}

static void draw_number(int x, int y, uint32_t value, int digits) {
  int i;
  for (i = digits - 1; i >= 0; i--) {
    draw_digit(x + i * 4, y, value % 10, COLOR_WHITE);
    value /= 10;
  }
}

static void draw_cell(int col, int row, uint8_t type, const uint16_t *asset) {
  if (row < 0 || row >= TETRIS_FILAS || col < 0 || col >= TETRIS_COLUMNAS)
    return;
  draw_asset(LAYER_SPRITE, TETRIS_BOARD_X + col * TETRIS_CELL,
             TETRIS_BOARD_Y + row * TETRIS_CELL, 3, 3, asset);
}

static void draw_piece(uint8_t type, uint8_t rot, int px, int py,
                       const uint16_t *asset) {
  const int8_t *shape = tetris_forma(type, rot);
  int i;
  for (i = 0; i < 4; i++)
    draw_cell(px + shape[2 * i], py + shape[2 * i + 1] - TETRIS_FILAS_OCULTAS,
              type, asset);
}

static void draw_board(void) {
  int row, col;
  fill_rect(LAYER_BG, 0, 0, 64, 64, COLOR_BLACK);
  fill_rect(LAYER_BG, TETRIS_BOARD_X - 1, TETRIS_BOARD_Y - 1,
            TETRIS_COLUMNAS * TETRIS_CELL + 2, TETRIS_FILAS * TETRIS_CELL + 2,
            0x333);
  fill_rect(LAYER_BG, TETRIS_BOARD_X, TETRIS_BOARD_Y,
            TETRIS_COLUMNAS * TETRIS_CELL, TETRIS_FILAS * TETRIS_CELL, 0x001);

  for (row = 0; row < TETRIS_FILAS; row++)
    for (col = 0; col < TETRIS_COLUMNAS; col++) {
      uint8_t cell = tetris_celda(&tetris, col, row);
      if (cell)
        draw_cell(col, row, cell - 1, block_assets[cell - 1]);
    }

  if (!tetris.juego_terminado) {
    int shadow = tetris_sombra_py(&tetris);
    if (shadow != tetris.py)
      draw_piece(tetris.tipo, tetris.rot, tetris.px, shadow, BloqueSombra);
    draw_piece(tetris.tipo, tetris.rot, tetris.px, tetris.py,
               block_assets[tetris.tipo]);
  }
}

static void draw_next(void) {
  const int8_t *shape = tetris_forma(tetris.siguiente, 0);
  int i;
  int min_x = 4, min_y = 4, max_x = 0, max_y = 0;
  for (i = 0; i < 4; i++) {
    if (shape[2 * i] < min_x) min_x = shape[2 * i];
    if (shape[2 * i] > max_x) max_x = shape[2 * i];
    if (shape[2 * i + 1] < min_y) min_y = shape[2 * i + 1];
    if (shape[2 * i + 1] > max_y) max_y = shape[2 * i + 1];
  }
  int x0 = TETRIS_PANEL_X + (28 - (max_x - min_x + 1) * 3) / 2 - min_x * 3;
  int y0 = 5 + (14 - (max_y - min_y + 1) * 3) / 2 - min_y * 3;
  for (i = 0; i < 4; i++)
    draw_asset(LAYER_SPRITE, x0 + shape[2 * i] * 3,
               y0 + shape[2 * i + 1] * 3, 3, 3,
               block_assets[tetris.siguiente]);
}

void tetris_init(GameMode mode) {
  (void)mode;
  tetris_inicializar(&tetris, (uint32_t)milliseconds());
  pending_move = 0;
  pending_rotate = 0;
  pending_drop = 0;
  tetris_paused = 0;
  next_tick = milliseconds() + TETRIS_TICK_MS;
}

int tetris_input(int key) {
  /* The board exposes A/B/left/right. B is pause; leaving the game is
   * available from the pause screen, while gravity remains automatic. */
  if (key == BTN_B)
    return GAME_REQ_PAUSE;
  if (key == BTN_LEFT)
    pending_move = 1;
  else if (key == BTN_RIGHT)
    pending_move = 2;
  else if (key == BTN_DOWN)
    pending_move = 3;
  else if (key == BTN_UP)
    pending_drop = 1;
  else if (key == BTN_A)
    pending_rotate = 1;
  return GAME_DIRTY;
}

int tetris_tick(void) {
  EntradaTetris input = {0, 0, 0, 0, 0, 0};
  if (tetris.juego_terminado)
    return GAME_REQ_OVER;
  if (milliseconds() < next_tick)
    return GAME_OK;
  next_tick = milliseconds() + TETRIS_TICK_MS;
  if (pending_move == 1) input.izquierda = 1;
  if (pending_move == 2) input.derecha = 1;
  if (pending_move == 3) input.abajo = 1;
  input.caida_directa = pending_drop;
  input.rotar_der = pending_rotate;
  pending_move = 0;
  pending_drop = 0;
  pending_rotate = 0;
  tetris_actualizar(&tetris, input);
  return tetris.juego_terminado ? GAME_REQ_OVER : GAME_DIRTY;
}

void tetris_render(void) {
  cleanLayer(LAYER_SPRITE);
  draw_board();
  draw_next();
  draw_number(TETRIS_PANEL_X + 5, 24, tetris.puntaje > 99999 ? 99999 : tetris.puntaje, 5);
  draw_number(TETRIS_PANEL_X + 8, 36, tetris.nivel + 1, 2);
  draw_number(TETRIS_PANEL_X + 8, 48, tetris.lineas > 999 ? 999 : tetris.lineas, 3);
}

void tetris_pause(void) {
  cleanLayer(LAYER_SPRITE);
  draw_board();
  draw_next();
  fill_rect(LAYER_SPRITE, 8, 25, 48, 14, COLOR_BLUE);
  fill_rect(LAYER_SPRITE, 10, 27, 44, 10, COLOR_BLACK);
  draw_number(22, 30, 0, 1);
  draw_number(35, 30, 0, 1);
}

void tetris_game_over(void) {
  tetris_render();
  fill_rect(LAYER_SPRITE, 7, 22, 50, 20, COLOR_RED);
  fill_rect(LAYER_SPRITE, 9, 24, 46, 16, COLOR_BLACK);
  draw_number(16, 28, tetris.puntaje > 99999 ? 99999 : tetris.puntaje, 5);
  draw_number(25, 35, 0, 1);
}

void tetris_mode_menu(void) {
  /* The main menu artwork is already drawn by the shared screen renderer. */
}
