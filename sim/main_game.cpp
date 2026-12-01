// End-to-end CXXRTL test of aim_top (FLICK mode), driven like a player:
//   * watches the TFT output pixels, finds the red target, aims with the
//     emulated keypad (keys 1-9) until the target is under the crosshair,
//     then presses FIRE (SW_B)
//   * decodes the Text LCD bus, the 7-segment scan and the UART log
//   * writes two screenshots (PPM) for a visual check
// Built by tools/check_game.py.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <string>
#include <vector>
#include "aim_top.cc"

static cxxrtl_design::p_aim__top top;
static bool keys[12];                       // keypad state, index row*3+col
static unsigned btn = 0, dip = 0;
static long cyc = 0;

// ---- LCD decoder ----
static char lcd[33];
static int lcd_pos = 0;
static bool lcd_e_prev = false;
// ---- 7-segment decoder ----
static char segtxt[9] = "........";
// ---- UART decoder ----
static const int BIT = 33333333 / 115200;
static int u_state = 0; static long u_t = 0; static int u_bits = 0, u_val = 0;
static std::vector<int> ubytes;
// ---- screen capture ----
static std::vector<unsigned char> fb(800 * 480 * 3);
static int px_x = 0, px_y = 0; static long den_low = 0; static bool den_prev = false;
static bool frame_done = false;

static char seg2ch(unsigned s) {
    switch (s) {
        case 0xFC: return '0'; case 0x60: return '1'; case 0xDA: return '2';
        case 0xF2: return '3'; case 0x66: return '4'; case 0xB6: return '5';
        case 0xBE: return '6'; case 0xE0: return '7'; case 0xFE: return '8';
        case 0xF6: return '9'; case 0x00: return ' '; default: return '?';
    }
}

static void tick() {
    // keypad: columns of the currently driven row
    unsigned row = top.p_key__row.get<unsigned>(), col = 0;
    for (int r = 0; r < 4; r++)
        if (row & (1u << r))
            for (int c = 0; c < 3; c++)
                if (keys[r * 3 + c]) col |= 1u << c;
    top.p_key__col.set<unsigned>(col);
    top.p_btn.set<unsigned>(btn);
    top.p_dip.set<unsigned>(dip);
    top.p_step__sensor.set<bool>(true);
    top.p_clk__in.set<bool>(false); top.step();
    top.p_clk__in.set<bool>(true);  top.step();
    cyc++;

    // LCD: latch on falling edge of E
    bool e = top.p_lcd__e.get<bool>();
    if (lcd_e_prev && !e) {
        unsigned d = top.p_lcd__d.get<unsigned>();
        if (!top.p_lcd__rs.get<bool>()) {
            if (d == 0x80) lcd_pos = 0;
            if (d == 0xC0) lcd_pos = 16;
        } else if (lcd_pos < 32) {
            lcd[lcd_pos++] = (char)d;
        }
    }
    lcd_e_prev = e;
    // 7-seg: digit i active when com bit i low
    unsigned com = top.p_seg__com.get<unsigned>();
    for (int i = 0; i < 8; i++)
        if (!(com & (1u << i))) segtxt[7 - i] = seg2ch(top.p_seg__data.get<unsigned>());
    // UART receiver (8N1)
    bool tx = top.p_uart__tx.get<bool>();
    if (u_state == 0 && !tx) { u_state = 1; u_t = cyc + BIT / 2; u_bits = 0; u_val = 0; }
    else if (u_state == 1 && cyc >= u_t + BIT) {
        u_t += BIT;
        if (u_bits < 8) { u_val |= (tx ? 1 : 0) << u_bits; u_bits++; }
        else { ubytes.push_back(u_val); u_state = 0; }
    }
    // screen capture
    bool den = top.p_tft__den.get<bool>();
    if (den) {
        if (px_x < 800 && px_y < 480) {
            int o = (px_y * 800 + px_x) * 3;
            fb[o] = top.p_tft__r.get<unsigned>(); fb[o + 1] = top.p_tft__g.get<unsigned>();
            fb[o + 2] = top.p_tft__b.get<unsigned>();
        }
        px_x++; den_low = 0;
    } else {
        if (den_prev) { px_x = 0; px_y++; if (px_y == 480) frame_done = true; }
        if (++den_low > 3000) px_y = 0;
    }
    den_prev = den;
}

static void run_frame() { frame_done = false; while (!frame_done) tick(); }
static void run_ms(int ms) { for (long i = 0; i < 33333L * ms; i++) tick(); }

static void save_ppm(const char *name) {
    FILE *f = fopen(name, "wb");
    fprintf(f, "P6 800 480 255\n");
    fwrite(fb.data(), 1, fb.size(), f);
    fclose(f);
}

static std::string lcd_text() {
    std::string s(lcd, 32);
    for (auto &c : s) if (c < 32 || c > 126) c = '.';
    return s.substr(0, 16) + " | " + s.substr(16, 16);
}

static bool find_target(double &cx, double &cy) {
    long n = 0; double sx = 0, sy = 0;
    for (int y = 0; y < 480; y++)
        for (int x = 0; x < 800; x++) {
            const unsigned char *p = &fb[(y * 800 + x) * 3];
            if ((p[0] == 230 && p[1] == 40 && p[2] == 40) || (p[0] == 255 && p[1] == 255 && p[2] == 255)) {
                n++; sx += x; sy += y;
            }
        }
    if (n < 20) return false;
    cx = sx / n; cy = sy / n;
    return true;
}

int main(int argc, char **argv) {
    const char *outdir = argc > 1 ? argv[1] : ".";
    char path[512];
    setvbuf(stdout, NULL, _IONBF, 0);
    memset(lcd, ' ', 32);
    dip = 0x84;                      // FLICK, medium targets, normal speed, UART log on
    btn = 0x01;                      // hold reset a moment
    run_ms(1);
    btn = 0;
    for (int i = 0; i < 6; i++) run_frame();
    printf("TITLE  lcd: [%s]  7seg: [%s]\n", lcd_text().c_str(), segtxt);
    snprintf(path, sizeof path, "%s/shot_title.ppm", outdir); save_ppm(path);

    btn = 0x80; run_ms(5); btn = 0;  // SW_H = start
    int hits_wanted = 3, fired = 0, frames = 0, last_fire = -100, hold_n = 0;
    bool saved = false;
    while (frames < 400) {
        run_frame(); frames++;
        if (frames % 25 == 0) { fprintf(stderr, "frame %d, fired %d\n", frames, fired); fflush(stderr); }
        double cx, cy;
        memset(keys, 0, sizeof keys);
        bool found = find_target(cx, cy);
        if (getenv("AIM_DEBUG"))
            fprintf(stderr, "dbg frame %d found %d cx %.1f cy %.1f hold %d\n", frames, found,
                    found ? cx : 0, found ? cy : 0, hold_n);
        if (!found) { keys[5] = (frames & 1); hold_n = 0; continue; }   // scan right
        if (!saved) { snprintf(path, sizeof path, "%s/shot_play.ppm", outdir); save_ppm(path); saved = true; }
        double dx = cx - 400, dy = cy - 240;
        // a key press shows up on screen 2-3 frames later, so near the target
        // only tap every 4th frame to avoid oscillating around it
        int h = (dx > 3) ? 1 : (dx < -3) ? -1 : 0;     // +1 = turn right
        int v = (dy < -3) ? 1 : (dy > 3) ? -1 : 0;     // +1 = look up
        // aim_ctrl speed after hold_n frames; stop early enough for the 3-frame lag
        int spd = hold_n < 8 ? 1 : (hold_n - 6 > 24 ? 24 : hold_n - 6);
        double dist = fabs(dx) > fabs(dy) ? fabs(dx) : fabs(dy);
        bool far = dist > 4.0 * spd + 8.0;
        if (h || v) {
            if (far || (frames % 4) == 0) {
                int r = (v == 1) ? 0 : (v == 0) ? 1 : 2;
                int c = (h == -1) ? 0 : (h == 0) ? 1 : 2;
                if (!(r == 1 && c == 1)) keys[r * 3 + c] = true;
            }
            hold_n = (far && hold_n < 255) ? hold_n + 1 : 0;
        } else if (frames - last_fire > 3) {
            hold_n = 0;
            btn = 0x02; run_ms(3); btn = 0;           // FIRE
            fired++; last_fire = frames;
            run_ms(12);                               // let the LCD refresh once
            printf("frame %3d  FIRE at target centre (%.1f, %.1f)  lcd: [%s]  7seg: [%s]\n",
                   frames, cx, cy, lcd_text().c_str(), segtxt);
            if (fired >= hits_wanted) break;
        }
    }
    for (int i = 0; i < 4; i++) run_frame();
    printf("PLAY   lcd: [%s]  7seg: [%s]  led: %02X\n", lcd_text().c_str(), segtxt,
           top.p_led.get<unsigned>());
    keys[11] = true; run_ms(10); memset(keys, 0, sizeof keys);   // '#' = stop
    for (int i = 0; i < 4; i++) run_frame();
    printf("RESULT lcd: [%s]  7seg: [%s]\n", lcd_text().c_str(), segtxt);
    printf("UART bytes (%zu):", ubytes.size());
    for (size_t i = 0; i < ubytes.size(); i++) printf("%s%02X", (i % 8 == 0) ? "\n  " : " ", ubytes[i]);
    printf("\nframes=%d fired=%d cycles=%ld\n", frames, fired, cyc);
    return 0;
}
