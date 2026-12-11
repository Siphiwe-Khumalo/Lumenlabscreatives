"""Shared timing for the festive video: picture (render.py) and sound (music.py) both read it."""

DUR = 30.0
FPS = 30

# Firework bursts: (time s, x 0..1, y 0..1, palette, size). Rockets launch 0.7 s earlier.
# Palettes: gold, white, blue (Pingo), flag (SA flag colours), rose.
BURSTS = [
    # Joburg skyline at night (17.0–19.4)
    (17.55, 0.30, 0.22, 'gold', 1.0),
    (18.05, 0.70, 0.18, 'blue', 0.9),
    (18.55, 0.52, 0.12, 'flag', 1.1),
    (19.00, 0.16, 0.16, 'white', 0.8),
    # Soweto celebration night: small, high, away from faces (19.2–20.8)
    (19.75, 0.86, 0.10, 'gold', 0.55),
    # Durban skyline countdown (22.0–24.2): bursts on "1" and the cut
    (23.40, 0.30, 0.20, 'gold', 1.0),
    (23.75, 0.72, 0.16, 'flag', 1.05),
    # Finale with the Pingo logo (24–30)
    (24.15, 0.50, 0.26, 'gold', 1.5),
    (24.60, 0.18, 0.22, 'blue', 1.0),
    (25.05, 0.82, 0.20, 'flag', 1.1),
    (25.80, 0.10, 0.48, 'rose', 0.8),
    (26.40, 0.90, 0.46, 'gold', 0.9),
    (27.10, 0.24, 0.12, 'white', 0.9),
    (27.70, 0.76, 0.10, 'gold', 1.0),
    (28.30, 0.12, 0.30, 'flag', 0.9),
    (28.80, 0.88, 0.28, 'blue', 0.9),
]

# Big "3, 2, 1" countdown over the Durban skyline.
COUNTDOWN = [(22.20, '3'), (22.80, '2'), (23.40, '1')]
