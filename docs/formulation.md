# P-SFLS Mathematical Formulation

All internal solver quantities use SI units (`m`, `kg`, `s`, `N`, `Pa`, `W`, `K`).
Problem decks (`examples/*.json`) and GUI fields convert engineering units (`mm`, `m/min`, `g`, `MPa`, `°C`, `µm`) at the I/O boundary.

## 1. Planar Lookahead Kinematics (`src/kinematics`)

A closed planar contour is discretized into linear segments $\mathbf{p}_0, \dots, \mathbf{p}_n$ with unit tangents $\hat{\mathbf{u}}_i$ and lengths $L_i$.
At vertex $i$ with turning angle $\theta_i = \arccos(\hat{\mathbf{u}}_{i-1}\cdot\hat{\mathbf{u}}_i)$, enforcing a maximum chordal corner deviation $\delta$ under acceleration bound $a$ yields the corner speed cap:

$$v_{c,i} = \min\!\left(v_f,\;\sqrt{\frac{a\,\delta\,\sin((\pi - \theta_i)/2)}{\max(1 - \sin((\pi - \theta_i)/2),\, 10^{-9})}}\right)$$

Forward and backward kinematic passes enforce $v_i \le \sqrt{v_{i\mp 1}^2 + 2 a L}$ with $v_0 = v_n = 0$.
Each segment is then sampled at fixed step $\Delta t = 50\,\mu\text{s}$ using its exact trapezoidal velocity profile $(t_a, t_{cr}, t_d)$.

## 2. Two-Mass Belt-Stage Dynamics (`src/dynamics`)

Each planar axis couples the reflected motor rotor mass $m_m = N_d J_m / r_p^2$ to the optical head mass $m_s$ through a timing belt of stiffness $k_b$ and viscous damping $c_b = 2\zeta\sqrt{k_b m_s}$ ($\zeta = 0.03$):

$$m_m \ddot{x}_m = F_c - F_b, \qquad m_s \ddot{x}_s = F_b, \qquad F_b = k_b(x_m - x_s) + c_b(\dot{x}_m - \dot{x}_s)$$

The discrete-time controller updates at period $T_c = 250\,\mu\text{s}$ (4 kHz) using one-period delayed encoder feedback $(x_m, \dot{x}_m)$, bandwidth $f_c = \min(f_{\text{loop}}, f_n/3)$ where $f_n = \frac{1}{2\pi}\sqrt{k_b/m_s}$, and optional Zero-Vibration (ZV) two-impulse input shaping delayed by half the assumed ringing period.
Contour fidelity is reported as the perpendicular distance from the actual head path $\mathbf{x}_s(t)$ to the planned contour (separating contour error from pure phase lag).

## 3. Lamination Laydown Mechanics (`src/mechanics`)

For a cut electrical-steel ring of thickness $t$, density $\rho = 7650\,\text{kg/m}^3$, modulus $E = 200\,\text{GPa}$, outer radius $r_o$, bore radius $r_i$, ring area $A$, and yoke width $b$:

- **Single-tab cantilever droop**: $\delta_{\text{droop}} = \frac{W (2 r_o)^3}{8 E I}$ with $I = 2(r_o - r_i)t^3 / 12$.
- **Tab shear**: $F_{\text{tab}} = n_{\text{tab}}\, w_{\text{tab}}\, t\, \tau_y$ with $\tau_y = 0.6 \times 450\,\text{MPa}$.
- **Squeeze-film air settling** (Stefan/Reynolds 1D strip approximation of width $b$, air viscosity $\mu = 1.8\times 10^{-5}\,\text{Pa}\cdot\text{s}$): $t_{\text{settle}}(h) = \frac{\mu b^2}{2 p h^2}$.
- **Strip preheat over a hot nest**: lumped capacitance across air gap $g_z$ plus radiation ($h_r = 10\,\text{W/m}^2\text{K}$), $\tau = \rho c_p t / (k_{\text{air}}/g_z + h_r)$.

## 4. Axisymmetric Hot-Press Thermal Finite Volume (`src/thermal`)

The lamination stack occupies the hollow cylinder $r \in [r_i, r_o]$, $z \in [0, H]$ with anisotropic thermal conductivity $k_r = f_{\text{fill}} k_{\text{plane}}$ along sheets ($k_{\text{plane}} = 28\,\text{W/m}\cdot\text{K}$, $f_{\text{fill}} = 0.95$) and $k_z = k_{\text{across}}$ across the varnish interfaces:

$$\rho c_p f_{\text{fill}} \frac{\partial T}{\partial t} = \frac{1}{r}\frac{\partial}{\partial r}\!\left(r k_r \frac{\partial T}{\partial r}\right) + \frac{\partial}{\partial z}\!\left(k_z \frac{\partial T}{\partial z}\right)$$

Boundary conditions:

- Top & bottom faces ($z = 0, H$): Robin contact to platens at $T_{\text{hot}}$ via $h_{\text{face}} = 2000\,\text{W/m}^2\text{K}$.
- Outer radius ($r = r_o$): Robin conduction across radial sleeve air gap $g_{\text{out}}$, $h_{\text{out}} = k_{\text{air}} / g_{\text{out}}$ (when sleeve heated).
- Inner bore ($r = r_i$): Robin conduction across radial bore-post air gap $g_{\text{in}}$ weighted by 0.5 tooth-tip coverage, $h_{\text{in}} = 0.5\, k_{\text{air}} / g_{\text{in}}$ (when post heated).

Discretized by cell-centered finite volumes on an $N_r \times N_z$ cylindrical grid and integrated explicitly with time step $\Delta t = 0.2 \min(\Delta r^2 C / k_r,\, \Delta z^2 C / k_z)$ (well inside the 2D diffusive CFL stability limit) until $\min_{i,j} T_{i,j} \ge T_{\text{target}}$.
