#include "HUB75.h"
#include "VfemtoRV32_bench.h"
#include "verilated.h"
#include <GLFW/glfw3.h>
#include <fenv.h>
#include <xmmintrin.h>
#include <cstdint>
#include <memory>

namespace {

// Control NES emulado con el teclado del PC. El orden de los bits es el del
// mando (y el de nes_top.v): 0 A, 1 B, 2 Select, 3 Start, 4 arriba,
// 5 abajo, 6 izquierda, 7 derecha.
struct KeyBinding {
  int glfw_key;
  int nes_bit;
};

constexpr KeyBinding kBindings[] = {
    {GLFW_KEY_Z, 0},           // A
    {GLFW_KEY_X, 1},           // B
    {GLFW_KEY_RIGHT_SHIFT, 2}, // Select
    {GLFW_KEY_ENTER, 3},       // Start
    {GLFW_KEY_UP, 4},
    {GLFW_KEY_DOWN, 5},
    {GLFW_KEY_LEFT, 6},
    {GLFW_KEY_RIGHT, 7},
};

// Hace lo mismo que el CD4021 del mando: mientras LATCH esta en alto copia
// los botones; cada flanco de subida de CLOCK pasa al siguiente. DATA va en
// logica negativa (0 = presionado), igual que el mando real.
class NesPad {
public:
  uint8_t data(uint8_t latch, uint8_t clock, const HUB75 &screen) {
    if (latch) {
      shift_ = 0;
      for (const auto &b : kBindings)
        if (screen.isKeyPressed(b.glfw_key))
          shift_ |= (uint8_t)(1u << b.nes_bit);
    } else if (clock && !prev_clock_) {
      shift_ >>= 1; // despues del octavo bit solo quedan botones sueltos
    }
    prev_clock_ = clock;
    return (shift_ & 1u) ? 0 : 1;
  }

private:
  uint8_t shift_ = 0;
  uint8_t prev_clock_ = 0;
};

} // namespace

int main(int argc, char **argv, char **env) {
  (void)env;
  Verilated::commandArgs(argc, argv);

  fesetround(FE_TOWARDZERO);
  _MM_SET_FLUSH_ZERO_MODE(_MM_FLUSH_ZERO_ON);

  auto top = std::make_unique<VfemtoRV32_bench>();
  HUB75 screen(
      top->r0, top->g0, top->b0,
      top->r1, top->g1, top->b1,
      top->addr, top->clk_out, top->latch, top->oe);
  NesPad pad;

  top->pclk = 0;
  top->nes_data = 1; // nada presionado
  top->eval();

  while (!Verilated::gotFinish() && !screen.shouldClose()) {
    top->nes_data = pad.data(top->nes_latch, top->nes_clock, screen);

    screen.eval();
    top->pclk = !top->pclk;
    top->eval();
  }

  top->final();
  return 0;
}
