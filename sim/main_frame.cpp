// CXXRTL driver for sim/tb_frame.v: clocks the design and dumps every scanned
// pixel as "x y r g b" lines, then the target projection.  Built and checked by
// tools/check_sim.py.
#include <cstdio>
#include <cstdlib>
#include "tb_frame.cc"

int main(int argc, char **argv) {
    long ncyc = argc > 1 ? atol(argv[1]) : 200000;
    const char *out = argc > 2 ? argv[2] : "pixels.txt";
    cxxrtl_design::p_tb__frame top;
    FILE *f = fopen(out, "w");
    if (!f) return 1;
    for (long c = 0; c < ncyc; c++) {
        top.p_clk.set<bool>(false);
        top.step();
        top.p_clk.set<bool>(true);
        top.step();
        if (top.p_ovalid.get<bool>()) {
            fprintf(f, "%u %u %u %u %u\n", top.p_ox.get<unsigned>(), top.p_oy.get<unsigned>(),
                    top.p_r.get<unsigned>(), top.p_g.get<unsigned>(), top.p_b.get<unsigned>());
        }
    }
    fprintf(f, "VIS %u\n", top.p_vis.get<unsigned>());
    fprintf(f, "CX %llu\n", (unsigned long long)top.p_cx__bus.get<uint64_t>());
    fprintf(f, "CY %llu\n", (unsigned long long)top.p_cy__bus.get<uint64_t>());
    fprintf(f, "CH %u\n", top.p_center__h.get<unsigned>());
    fclose(f);
    return 0;
}
