[English](./README.md) | **한국어**

# FPGA 3D 에임 트레이너 (Spartan-7 xc7s75 실습 보드)

[![CI](https://github.com/Jungur1/fpga-3d-aim-trainer/actions/workflows/ci.yml/badge.svg)](https://github.com/Jungur1/fpga-3d-aim-trainer/actions/workflows/ci.yml) [![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](./LICENSE)

레이캐스팅으로 3D 방(16×16칸)을 그리고, 거리에 따라 크기가 달라지는 원형 표적을 띄우는 조준 훈련 게임이다. 프레임버퍼가 없다. 매 프레임 화면 800열의 벽 높이와 표적 3개의 위치·크기만 계산해서 33.33 MHz, 60 fps로 화면을 그린다.

- **브라우저 라이브 시뮬레이터 (비트 단위 일치)**: https://jungur1.github.io/jungur1-portfolio/demos/fpga-aim-trainer/

<p align="center">
  <img src="./docs/shot_play.png" alt="FPGA 3D 에임 트레이너 플레이 화면" width="48%" />
  <img src="./docs/shot_title.png" alt="FPGA 3D 에임 트레이너 타이틀 화면" width="48%" />
</p>

## 폴더 구성

| 경로 | 내용 |
| --- | --- |
| `rtl/` | Verilog 설계 (top: `aim_top.v`). `rom_*.v`는 `tools/gen_roms.py`가 만든 ROM |
| `constr/aim_top.xdc` | 핀·클럭 제약 |
| `build.tcl` | Vivado 프로젝트 생성 + 합성·구현·비트스트림 |
| `program.tcl` | JTAG로 보드에 비트스트림을 굽는 스크립트 |
| `sim/tb_vivado.v`, `sim/tb_frame.v` | Vivado 시뮬레이터(xsim)용 테스트벤치. 화면 80줄을 `pixels.txt`로 저장 |
| `tools/golden_model.py` | RTL과 비트 단위까지 같은 Python 기준 모델. 화면을 PNG로 렌더링 |
| `tools/check_sim.py`, `tools/check_game.py` | Yosys CXXRTL로 RTL을 돌려 기준 모델과 비교 / 게임 한 판을 자동 플레이 |
| `tools/shot_log.py` | PC에서 UART 사격 기록을 받아 CSV와 히스토그램으로 저장 |

## 빠른 시작 (Vivado)

1. 이 폴더를 **영문 경로**로 복사한다. 예: `C:\fpga\aim_trainer`. Vivado는 한글이 섞인 경로에서 오류가 난다.
2. Vivado Tcl 콘솔에서 아래를 실행한다. 프로젝트 생성부터 비트스트림까지 한 번에 진행된다.
   ```
   cd C:/fpga/aim_trainer
   source build.tcl
   ```
   프로젝트만 만들고 GUI에서 진행하려면 `vivado -mode batch -source build.tcl -tclargs project`로 실행한 뒤 `vivado/aim_trainer.xpr`을 연다.
3. 보드 설정
   - **클럭 선택 스위치를 F(50 MHz)** 에 둔다. MMCM이 50 MHz를 받아 33.33 MHz를 만든다.
   - 피에조 옆의 소리 방지 스위치를 켠다.
4. `source program.tcl`을 실행하거나, Hardware Manager에서 `vivado/aim_trainer.runs/impl_1/aim_top.bit`을 굽는다.

25 MHz(스위치 E)로 MMCM 없이 쓰려면 `aim_top`의 파라미터를 `USE_MMCM=0`, `CLK_HZ=25_000_000`으로 바꾼다. 이때 화면은 45 fps가 된다.

## 조작법

| 입력 | 기능 |
| --- | --- |
| 키패드 1·2·3·4·6·7·8·9 | 8방향 조준. 오래 누를수록 빨라짐. 여러 키 동시 입력 가능 |
| 키패드 5 | 위아래 시점 원위치 |
| 키패드 `*` / SW_H | 시작, 결과 화면에서 다음 |
| 키패드 `#` / SW_G | 세션 중단 |
| SW_B | 발사 |
| SW_A | 리셋 |

DIP 값은 낮은 번호 스위치부터 적었다(예: "1 0" = DIP1 켬, DIP2 끔).

| DIP | 0 0 | 1 0 | 0 1 | 1 1 |
| --- | --- | --- | --- | --- |
| 1–2 모드 | FLICK (표적 30개) | GRID (3개 동시, 60초) | TRACK (움직이는 표적, 30초) | REACT (반응속도 5회) |
| 3–4 표적 크기 | 크게 0.40칸 | 보통 0.25칸 | 작게 0.15칸 | 작게 0.15칸 |
| 5–6 조준 최대 속도 | 84°/s | 127°/s | 169°/s | 169°/s |

DIP7 = 피에조 음소거, DIP8 = UART 사격 기록 전송.

## 각 장치에 나오는 것

- **TFT**: 3D 방, 표적(빨강·하양 과녁), 화면 중앙의 초록 조준선. REACT 모드에서는 대기 중 빨간 화면, 신호가 오면 초록 화면.
- **Text LCD**:
  - 1행: 모드 이름과 명중/발사 수(`FLICK H012/S015`)
  - 2행: 평균 처치 시간과 명중률(`AV 0412  AC 080%`)
- **7-seg**: 왼쪽 4자리는 직전 처치 시간(ms), 오른쪽은 남은 표적 수 또는 남은 초, TRACK은 표적 위 체류 비율(%).
- **LED 8개**: 연속 명중 수(콤보) 막대. 타이틀 화면에서는 선택한 모드.
- **RGB LED**: 명중하면 초록, 빗나가면 빨강으로 깜빡인다. 대기 중에는 파랑.
- **피에조**: 명중·빗나감·표적 등장·REACT 신호·종료 효과음.
- **스텝 모터**: 세션 동안 한 바퀴 도는 타이머 다이얼. 끝나면 자기 센서 위치(원점)로 돌아간다.
- **UART**(115200 8N1): 발사마다 8바이트 기록을 보낸다. `python tools/shot_log.py COM5`로 받는다.

## 검증 결과 (이 PC에서 실행)

- **Yosys 7-series 합성**(`synth_xilinx`): LUT 5,583개, FF 1,962개, DSP48E1 28개, RAMB36E1 3개 + RAMB18E1 2개, MMCM 1개. 래치는 0개 (Yosys 0.71, `synth_xilinx -family xc7`, CI에서 매번 검사).
- **RTL과 Python 기준 모델 픽셀 비교**(`tools/check_sim.py`, Yosys CXXRTL): 모두 불일치 0개.
  - 정면(heading 0): 6.4만 픽셀
  - 45°, 시점 아래(+80 px): 화면 전체 38.4만 픽셀
  - 237°, 시점 위(−150 px): 9.6만 픽셀
  - 세 경우 모두 표적 투영(가시성, 중심 좌표)과 중앙 벽 높이도 일치했다.
- **게임 자동 플레이**(`tools/check_game.py`): `aim_top` 전체를 1억 사이클(172프레임) 시뮬레이션했다. 봇은 TFT 출력에서 표적을 찾아 키패드로 조준하고 SW_B로 쏜다.
  - 결과: 3발 3명중.
  - Text LCD 버스를 해독하면 `FLICK H003/S003 | AV 0936  AC 100%`가 나오고, `#`을 누르면 `END FLICK *NEXT`로 바뀐다.
  - 7-seg에는 `1113 027`(직전 처치 시간, 남은 표적 수)이 나온다.
  - LED는 콤보 3개를 표시한다.
  - UART 패킷 3개는 처치 시간 914·781·1113 ms이고 체크섬도 맞다.

Vivado에서 합성·타이밍을 실제로 돌려 본 것은 아니다. 처음 빌드한 뒤 `vivado/timing.txt`에서 WNS가 0 이상인지 확인한다. 33 MHz라 여유가 클 것으로 예상한다.

## 보드에서 먼저 확인할 것

자료끼리 서로 맞지 않거나, 보드 매뉴얼에만 나오는 부분이다.

| 항목 | 증상 | 조치 |
| --- | --- | --- |
| 스텝 모터 1회전 스텝 수 | 다이얼이 한 바퀴를 못 돌거나 더 돈다 | `aim_top`의 `STEPS_PER_REV`(기본 400 half-step)를 실측값으로 바꾼다 |
| 자기 센서 극성 | 원점을 못 찾고 1.25바퀴 뒤 포기한다 | `stepper`의 `SENSOR_ACTIVE_LOW`를 0으로 바꾼다 |
| UART 핀 방향 | PC에 데이터가 안 온다 | XDC에서 `uart_tx`를 U3에서 U4로 바꾼다 |
| 7-seg 자리 순서 | 숫자가 좌우로 뒤집혀 보인다 | `seg7_driver`의 `~(8'd1 << i)`를 `~(8'h80 >> i)`로 바꾼다 |
| 키패드 행/열 방향 | 키가 엉뚱하게 반응한다 | XDC의 `key_row`/`key_col` 핀 순서를 뒤집는다(실습 코드와 매뉴얼의 번호 순서가 반대) |
| 피에조·RGB LED·스텝 모터·UART 핀 | 실습 PINMAP에 없고 매뉴얼에만 있다 | 조교에게 확인 |
| TFT VSYNC | 실습 코드는 VSYNC를 내리지 않았다(DE 모드). 이 설계는 524번째 줄에서 1줄 동안 내린다 | 화면이 흔들리면 `tft_timing.v`의 `vsync_n`을 `1'b1`로 고정 |

## 설계 요약

| 모듈 | 역할 |
| --- | --- |
| `clk_gen` | MMCM 50 → 33.33 MHz, TFT 클럭은 ODDR로 출력 |
| `tft_timing` | 11주차 실습과 같은 카운터(1056×525, DE 211–1010 / 23–502) |
| `raycaster` | 열 0–799를 DDA로 계산. 열 각도는 atan ROM을 써서 벽이 곧게 보이고, 열당 약 45클럭(프레임의 7%) |
| `col_buf` | 열 높이를 두 벌 두고(RAMB36 1개) vsync 때 교체 |
| `sprite_proj` | 표적 3개를 화면에 투영. 표적당 나눗셈 1번 |
| `render` | 3단 파이프라인: 천장·벽·바닥 + 표적(벽에 가려지는지 판정) + 조준선 |
| `aim_ctrl` | 키패드 8방향 + 가속 곡선, 위아래 시점은 지평선 이동(±160 px) |
| `aim_game` | 4개 모드, 표적 생성(LFSR), 명중 판정, 기록 측정 |
| `stats_calc`, `display_fmt` | 평균·명중률 나눗셈, LCD 문자열·7-seg 숫자 생성 |
| `lcd_driver`, `seg7_driver`, `keypad_scan` | 실습 모듈을 10 kHz·1 kHz 클럭 인에이블 방식으로 다시 작성 |
| `sound`, `stepper`, `uart_log` | 피에조 효과음, 타이머 다이얼, 사격 기록 전송 |

## Python 도구

GitHub Actions(`.github/workflows/ci.yml`, `ubuntu-latest`)가 push마다 합성 검사(래치 0개)와 RTL-모델 비트 일치 검증 3종을 돌립니다.

```
python -m pip install pillow yowasp-yosys ziglang pyserial matplotlib
python tools/gen_roms.py              # ROM 다시 생성 (상수를 바꿨을 때)
python tools/golden_model.py          # 기준 모델 화면 -> sim/golden_frame.png
python tools/check_sim.py --rows 80   # RTL vs 기준 모델 픽셀 비교
python tools/check_synth.py           # Yosys 합성, 래치가 하나라도 있으면 실패
python tools/check_game.py            # 게임 한 판 자동 플레이 (수 분 소요)
python tools/shot_log.py COM5         # 보드의 사격 기록 수신
```

## 라이선스

MIT License — [LICENSE](./LICENSE) 참고.
