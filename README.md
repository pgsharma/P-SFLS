<p align="center">
  <img src="docs/assets/app_icon.png" width="96" height="96" alt="P-SFLS Icon">
</p>

<h1 align="center">P-SFLS</h1>

<p align="center">
  <b>Pragun's Superfast Laser Simulation</b><br>
  Sub-25 ms coupled laser-kinematics, belt-stage servo dynamics, and 2D hot-press thermal simulator for laminated electric-motor cores — with a zero-dependency native macOS UI and headless CLI.
</p>

<p align="center">
  <a href="https://github.com/pgsharma/P-SFLS/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/pgsharma/P-SFLS/ci.yml?branch=main&style=flat-square&label=macOS%20CI" alt="CI Status"></a>
  <a href="https://github.com/pgsharma/P-SFLS/releases/latest"><img src="https://img.shields.io/github/v/release/pgsharma/P-SFLS?style=flat-square" alt="Latest Release"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-informational?style=flat-square" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-zero%20deps-orange?style=flat-square" alt="Swift Zero Dependencies">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green?style=flat-square" alt="MIT License"></a>
</p>

<p align="center">
  <img src="docs/assets/hero_laser_path.png" width="100%" alt="P-SFLS native macOS application showing 24-slot stator laser cutting trajectory and live solver summary">
</p>

---

## Why P-SFLS Exists

Prototyping laminated electric-motor cores by laser-cutting bonding-varnish (Backlack) electrical steel couples four physical problems that standard CAM and FEA tools treat in isolation:

1. **Corner-limited laser kinematics (20 kHz):** High-slot-count stator profiles force sharp reversals around tooth tips; cutting speed is bounded by chordal tolerance (`20 µm`) and stage acceleration, not nominal feed rate.
2. **Compliant belt-stage servo dynamics (4 kHz):** Direct-drive timing-belt stages excite structural ringing at sharp slot corners unless belt stiffness, reflected rotor inertia, and Zero-Vibration (ZV) input shaping are tuned together.
3. **Micro-tab laydown & strip preheat:** Thin `0.20 mm` laminations droop on their last micro-tab, settle slowly on an air squeeze-film, and prematurely cure if the electrical-steel strip hovers too close to a `240 °C` stacking sleeve.
4. **Anisotropic 2D core heat-up during hot-press bonding:** Electrical steel conducts heat `~14×` faster *along* laminations (`28 W/m·K`) than *across* varnish interfaces (`~2 W/m·K`), so radial air gaps between the stack and heated tooling dominate bonding cycle time.

P-SFLS solves all four coupled domains in **~20 ms** in pure compiled Swift, letting you drag any parameter in the native macOS UI (or sweep decks from the CLI) and immediately see the coupled mechanical, dynamic, and thermal consequences.

### Example Engineering Finding: Radial Air-Gap Sensitivity

A seemingly harmless `0.45 mm` radial clearance in a heated stacking sleeve drops air-gap conductance from `1,500` to `67 W/m²·K`, stretching core heat-up to `220 °C` from **80.8 s** to **364.2 s** (`4.5×` slower) — nearly erasing the benefit of heated sidewalls:

<p align="center">
  <img src="docs/assets/gap_sweep.svg" width="88%" alt="Hot-press core heat-up time vs radial sleeve and bore-post air gap">
</p>

---

## Visual Tour

| 2D Axisymmetric Hot-Press Thermal Field | 4 kHz Belt-Stage Dynamics & Cure Traces |
| :---: | :---: |
| <img src="docs/assets/thermal_cross_section.png" width="100%" alt="2D axisymmetric finite-volume thermal field inside laminated stator cross-section"> | <img src="docs/assets/traces.png" width="100%" alt="Contour off-path error, belt motor drive force, and hot-press core temperature plots"> |
| *Cell-centered `(r, z)` finite-volume heat map with live sleeve & bore-post air-gap conductance and time scrubbing.* | *Perpendicular contour error vs. `20 µm` spec, motor RMS/peak force vs. continuous rating, and minimum/mean stack cure curves.* |

---

## Quick Start

### Option 1: Download Prebuilt macOS App
Download `P-SFLS-v0.1.0-macos-arm64.zip` from the [Releases page](https://github.com/pgsharma/P-SFLS/releases/latest), unzip, and open **`P-SFLS.app`** (also includes the `psfls` CLI binary).

### Option 2: Build from Source (~3 seconds, zero external dependencies)
Requires macOS 14+ with Apple Command Line Tools (`xcode-select --install`). No Xcode project, CocoaPods, or third-party packages required.

```bash
git clone https://github.com/pgsharma/P-SFLS.git
cd P-SFLS

make run       # Build and launch native dist/P-SFLS.app
make cli       # Build headless solver -> .build/psfls
make test      # Run 40 analytical, convergence & regression checks
```

---

## Headless CLI & Examples

Like **FEMM** (`fkern`) and **GetDP** (`getdp`), the numerical kernel runs identically without the GUI against declarative JSON problem decks in [`examples/`](examples/):

```bash
$ .build/psfls examples/stator_24s20p_loose.json
==========================================================================
P-SFLS :: 24s20p Stator — Loose Sleeve (450/430 um)  (solved in 21.8 ms)
==========================================================================
  Contours        : 2015.6 mm total | 7.69 s cut/sheet | 9.06 s/sheet total
  Stage dynamics  : 42.3 um off-path (limit 20 um) | 58.3 N RMS / 416.7 N peak (cont 212 N) | f_n 159 Hz
  Laydown         : 4.77 g ring | 1.42 mm droop | 48.6 N tab shear | 3-step preheat 224 C
  Nest clearances : 450 um/side OD (sleeve Ø112.00) | 430 um/side bore (post Ø68.00)
  Hot press (240C): 363.3 s heat-up (20 um ref 80.3 s | faces-only 455.6 s) | 9.35 kN stator
  Cycle rollup    : 21.1 min stacking + 11.4 min press/cool = 32.5 min total
==========================================================================
```

Export machine-readable `summary.json`, `dynamics.csv`, and `thermal.csv`, or sweep radial tooling clearances:

```bash
.build/psfls examples/stator_24s20p_tight.json --out out/tight
.build/psfls --sweep-gap examples/stator_24s20p_loose.json
```

```text
  gap_um   h_out (W/m2K)   h_in (W/m2K)   heat_up_s   heat_up_min   ratio
      20          1500.0          750.0        80.8          1.35    1.00x
      40           750.0          375.0       128.5          2.14    1.59x
      75           400.0          200.0       187.7          3.13    2.32x
     150           200.0          100.0       262.4          4.37    3.25x
     250           120.0           60.0       314.7          5.25    3.89x
     450            66.7           33.3       364.2          6.07    4.51x
```

---

## Performance & Verification

All internal solver quantities use SI units (`m`, `kg`, `s`, `N`, `Pa`, `W`, `K`). Governing equations, boundary conditions, and CFL stability limits are documented in [`docs/formulation.md`](docs/formulation.md).

| Example Deck | Cut / Sheet | Off-Path Error | Heat-Up (→ 220 °C) | Full Coupled Solve (M-series) |
| :--- | ---: | ---: | ---: | ---: |
| [`stator_24s20p_loose.json`](examples/stator_24s20p_loose.json) (`450/430 µm`) | 7.69 s | 42.3 µm | 363.3 s | **~22 ms** |
| [`stator_24s20p_tight.json`](examples/stator_24s20p_tight.json) (`20/20 µm`) | 7.69 s | 42.3 µm | 80.8 s | **~20 ms** |
| [`stator_24s20p_highspeed.json`](examples/stator_24s20p_highspeed.json) (`50 m/min, 5 g, 40 µm`) | 4.99 s | 43.0 µm | 128.5 s | **~16 ms** |

`make test` runs **40 deterministic checks** in [`tests/verify.swift`](tests/verify.swift):
- **Kinematics:** Exact analytical trapezoidal rest-to-rest duration (`±1e-4 s`) and 90° corner chordal speed cap (`±1e-6 m/s`).
- **Belt-Stage ODE:** Exact two-mass natural frequency $f_n = \frac{1}{2\pi}\sqrt{k_b/m_s}$ and bounded tracking error/force on the 24-slot stator outline.
- **Laydown Mechanics:** Cantilever droop, micro-tab shear, and exact $1/h^2$ Stefan squeeze-film scaling.
- **Thermal Finite Volume:** 1D analytical Fourier slab diffusion benchmark (`< 1%` error vs. infinite series) and 2D cylindrical grid-refinement convergence (`12×16` vs. `22×30`, `< 2.5%`).

---

## Architecture

Structured with strict separation between the numerical kernel, problem decks, verification suite, and thin GUI frontend:

```text
P-SFLS/
├── Makefile                    # Targets: test, cli, gui, app, run, docs-assets, clean
├── docs/
│   ├── formulation.md          # Governing equations, discretization, BCs, units
│   └── assets/                 # Native macOS screenshots & SVG sensitivity plots
├── data/
│   └── stator_24s20p.json      # 24-slot / 20-pole lamination contours (6 µm chord tol)
├── examples/                   # Declarative JSON problem decks
├── src/
│   ├── geometry/               # Planar contours, lamination & fixture geometry
│   ├── kinematics/             # Corner-limited lookahead trajectory planner (20 kHz)
│   ├── dynamics/               # Two-mass belt-stage ODE & ZV input shaper (4 kHz)
│   ├── mechanics/              # Cantilever droop, tab shear, squeeze-film settling
│   ├── thermal/                # 2D axisymmetric cylindrical finite-volume PDE solver
│   ├── solver/                 # ProblemDeck I/O, SolverDriver, CSV/JSON exporter
│   ├── cli/                    # Headless `psfls` CLI binary
│   └── gui/                    # Thin native macOS SwiftUI + AppKit frontend
├── tests/verify.swift          # Analytical, convergence & regression suite
└── scripts/
    ├── bundle_app.sh           # Packages dist/P-SFLS.app with Info.plist & AppIcon.icns
    └── render_docs_assets.swift# Reproduces Retina @2x screenshots from live SwiftUI views
```

## License

Released under the [MIT License](LICENSE).
