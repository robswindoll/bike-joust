# Bike Joust

A 3D jousting game on bicycles, PC only, built in Godot 4 with GDScript.
Two riders charge each other down a tilt lane, each holding a long lance.
The core of the game is a reasonably realistic bicycle model: the contest
is about staying upright through the hit.

The owner (Robert) is an experienced simulation engineer and C++ developer
but is new to Godot and game development. Explain Godot-specific steps
plainly; do not explain dynamics or numerical methods.

## Current status

Milestone 1 is written but HAS NEVER BEEN RUN IN GODOT. The physics in
`bike_model.gd` was checked separately in a Python port and behaves
sensibly. Expect a few GDScript errors on first run.

**First task: get the project to load and run with no errors or warnings
that matter, changing as little as possible.** Then stop and let Robert
ride it.

## How to run and check

Godot has no installer; Robert unzipped it somewhere. Find the executable
(ask him if you can't) and use the `*_console.exe` variant on Windows so
output reaches the terminal. Confirm flags with `--help` for his version.

    godot --headless --path . --import            # scan scripts, build class cache
    godot --headless --path . --quit-after 600    # run main scene ~5 s, print errors
    godot --path .                                # run with a window, for Robert to play

After every change, run the first two commands and fix anything they
report before telling Robert it is ready. You cannot judge handling
feel: that needs Robert on the controller. Ask him to ride and report.

## Layout

    project.godot            120 Hz physics tick, Forward+ renderer
    main.tscn                one Node3D with main.gd; everything else is built in code
    scripts/bike_model.gd    BikeModel: the dynamics. No scene or engine dependencies.
    scripts/rider_input.gd   RiderInput: gamepad + keyboard -> model inputs
    scripts/bike.gd          Bike (Node3D): owns a model, steps it, poses placeholder meshes
    scripts/chase_camera.gd  ChaseCamera: follows using heading only (never rolls)
    scripts/hud.gd           Hud: debug readout, assist slider, manual-steering toggle
    scripts/main.gd          builds field, bike, camera, HUD; handles reset/bump buttons

Scenes are built in code for now. Moving pieces into `.tscn` files is
fine once things work, if it helps Robert edit them in the editor.

## Design decisions (do not change without asking)

- **Custom bike dynamics, not engine physics.** The bike is a small ODE
  model integrated each physics tick (semi-implicit Euler). Godot's
  physics (Jolt) is reserved for lance contact, ragdolls and crashes.
- **`bike_model.gd` stays engine-free**: no nodes, no Input, no scene
  access. Inputs are plain fields, then `step(dt)`. The AI opponent will
  drive the same class, and it may be ported to C++ later.
- **Model**: kinematic bicycle for yaw plus an inverted pendulum for lean.
  State: position (x, z), heading, speed, lean, lean rate, steer angle,
  rider weight offset (x, y). Single gear; crank torque falls linearly
  with cadence. Braking is capped by grip and by front pitch-over.
- **Sign conventions** (rider's view): steer > 0 right, lean > 0 right,
  heading clockwise from -Z, shift_x > 0 right, shift_y > 0 forward.
  Godot mapping: `rotation.y = -heading`, roll = rotate about +Z by `-lean`.
- **Assist**: by default the stick commands a lean angle and a simulated
  rider (feedback-linearised PD on lean) steers the bars. The assist
  slider (0..1) sets that rider's bandwidth and damping. "Manual
  steering" makes the stick the handlebar angle, so the player must
  countersteer; only a trail-like self-steer term helps.
- **Disturbances** enter through `apply_roll_impulse()`. The lance hit
  will use it; the B button is a test bump.
- **Input**: gamepad first (PS3 pad through DsHidMini in XInput mode),
  keyboard as fallback. Read directly in `rider_input.gd`.
- SI units everywhere, radians internally, degrees only for display.

## Roadmap

1. **Rideable bike** on a flat field with debug HUD. (written, untested)
2. **Lance**: held on the right; two aim axes (elevation, sweep) on a
   stick or the mouse; its mass and length shift the bike's balance.
3. **Quintain**: a static target to tune hit detection, impact impulse
   and scoring. Add collisions with the barrier.
4. **AI opponent** on the far side of the tilt barrier, using BikeModel
   with a controller in place of RiderInput.
5. **Unseating**: a hit beyond recovery hands the rider to Jolt as a
   ragdoll.
6. **Second human player**, split screen first.

Work one milestone at a time. Finish, verify, let Robert ride it, tune,
then move on.

## Working rules

- Placeholder box-and-cylinder art only until Robert asks for more.
- Keep tunable numbers as named fields at the top of the file that owns
  them, with units in a comment.
- When changing the model equations, state the change as an equation in
  your summary so Robert can check it.
- Prefer small, reviewable changes. Commit after each working step if the
  folder is a git repository; suggest `git init` if it is not.
- Never install software or drivers without asking.
