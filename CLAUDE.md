# Bike Joust

A 3D jousting game on bicycles, PC only, built in Godot 4 with GDScript.
Two riders charge each other down a tilt lane, each holding a long lance.
The core of the game is a reasonably realistic bicycle model: the contest
is about staying upright through the hit.

The owner (Robert) is an experienced simulation engineer and C++ developer
but is new to Godot and game development. Explain Godot-specific steps
plainly; do not explain dynamics or numerical methods.

## Current status

Milestone 1 (rideable bike) runs cleanly on Godot 4.8. Milestone 1.5
(individual pedals, legs, crash handoff to Jolt) is written and passes the
headless checks and scripted crash tests, but its feel and its crash tuning
HAVE NOT BEEN RIDDEN OR TUNED by Robert yet.

**Next: Robert rides 1.5 and reports; tune from his feedback. Do not start
milestone 2 until he says so.**

## How to run and check

Godot 4.8 stable is unzipped at `C:\Godot\Godot_v4.8-stable_win64.exe\`
(that is a folder). Use the console build inside it so output reaches the
terminal:
`C:\Godot\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe`

    godot --headless --path . --import            # scan scripts, build class cache
    godot --headless --path . --quit-after 600    # run main scene ~5 s, print errors
    godot --path .                                # run with a window, for Robert to play

After every change, run the first two commands and fix anything they
report before telling Robert it is ready. You cannot judge handling
feel: that needs Robert on the controller. Ask him to ride and report.

The headless run sends no input, so it never reaches a crash. To exercise
code that needs a particular state, write a throwaway script that
`extends SceneTree`, loads `res://main.tscn`, sets the model state and
prints what happens, and run it with `--script <file>` (add `--headless`
unless you need screenshots). Keep such scripts out of the project folder.

## Controls

    Gamepad   left stick: steer (lean command, or handlebar in manual mode)
              LT: left foot    RT: right foot   (analog)
              LB: front brake  RB: rear brake   (ramp to full over 0.3 s)
              right stick: shift weight         D-pad left/right: assist -/+
              Y: reset   B: test bump   X: toggle manual steering
    Keyboard  A/D steer   Z: left foot   X: right foot
              Space: front brake   S: rear brake
              Q/E shift weight left/right   I/K forward/back
              [ ] assist   R reset   B bump   M manual steering   Esc quit

Keep this list, the HUD help text in `hud.gd` and `README.txt` in step.

## Layout

    project.godot            120 Hz physics tick, Forward+ renderer, Jolt physics
    main.tscn                one Node3D with main.gd; everything else is built in code
    scripts/bike_model.gd    BikeModel: the dynamics. No scene or engine dependencies.
    scripts/rider_input.gd   RiderInput: gamepad + keyboard -> model inputs
    scripts/bike.gd          Bike (Node3D): owns a model, steps it, poses placeholder meshes
                             (frame, crank, pedals, IK legs); on a crash spawns the Jolt bodies
    scripts/chase_camera.gd  ChaseCamera: follows using heading only (never rolls);
                             follows the rider's body after a crash; shake
    scripts/hud.gd           Hud: debug readout, assist slider, manual-steering toggle
    scripts/main.gd          builds field, ground collider, bike, camera, HUD; handles
                             reset/bump buttons, crash dust and shake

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
  rider weight offset (x, y), crank angle. Single gear; crank torque falls
  linearly with cadence.
- **Pedals**: one input per foot. `crank_angle = 0` is the right pedal at
  the top, forward rotation positive. Each foot drives only on its own
  downstroke, torque proportional to `max(pedal_floor, sin)` of its crank
  angle; pushing on the upstroke does nothing. The crank freewheels: it
  turns (at wheel speed / gear ratio) only while the downstroke foot
  pushes, otherwise it holds its angle. Start and reset put the right
  pedal 60 degrees past top. Each push adds a roll torque toward the
  pushing side (foot force times the lateral pedal offset).
- **Out-of-sequence feedback**: the model reports `pedal_fight` (0..1) =
  the upstroke foot's input times |sin(crank_angle)|, and only while the
  downstroke foot is not pushing (wrong foot alone; holding both feet is
  not flagged, at Robert's request). It is feedback only and takes
  nothing off the drive torque. `rider_input.gd` turns it
  into gamepad rumble on the side of the foot at fault (left grip = left
  foot); the HUD shows the same thing in text for keyboard play.
- **Brakes**: front and rear are separate inputs. Front is capped by grip
  and by pitch-over. Rear is capped by rear-tire grip, which falls as
  braking (front or rear) unloads the rear wheel.
- **Legs** are drawn only: two-link inverse kinematics from a hip point on
  the rider to each pedal, knee forward. They do not feed the dynamics.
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
- **Crash**: the model does not simulate the fall. When lean passes
  `no_return_angle` (55 degrees) or lateral acceleration exceeds the tire
  limit, it sets `crashed`, `crash_reason` and `washed_out` and freezes.
  `bike.gd` then hides the model-driven bike and spawns two Jolt
  `RigidBody3D`s (bike, rider) with the model's position, attitude,
  forward speed, roll rate and yaw rate; a washout adds sideways speed at
  the tires. Collision shapes are generated from the placeholder meshes.
  The two bodies do not collide with each other (they start overlapped).
  Reset frees the bodies and restores the model-driven bike. Crash tuning
  numbers are at the top of `bike.gd`.
- **Input**: gamepad first (PS3 pad through DsHidMini in XInput mode),
  keyboard as fallback. Read directly in `rider_input.gd`, which also
  ramps the brake buttons.
- SI units everywhere, radians internally, degrees only for display.

## Roadmap

1. **Rideable bike** on a flat field with debug HUD. (done)
   1.5. **Individual pedals, legs, crash handoff**: per-foot pedalling
   with a freewheel, split brakes, IK legs, Jolt rigid bodies on a crash.
   (written and machine-checked; waiting for Robert to ride and tune)
2. **Lance**: held on the right; two aim axes (elevation, sweep) on a
   stick or the mouse; its mass and length shift the bike's balance.
3. **Quintain**: a static target to tune hit detection, impact impulse
   and scoring. Add collisions with the barrier.
4. **AI opponent** on the far side of the tilt barrier, using BikeModel
   with a controller in place of RiderInput.
5. **Unseating**: a hit beyond recovery hands the rider to Jolt as a
   ragdoll. Builds on the 1.5 crash handoff: replace the rigid rider body
   with jointed limbs, and let rider and bike collide once they part.
6. **Second human player**, split screen first.

Work one milestone at a time. Finish, verify, let Robert ride it, tune,
then move on.

## Working rules

- Placeholder box-and-cylinder art only until Robert asks for more.
- Keep tunable numbers as named fields at the top of the file that owns
  them, with units in a comment.
- When changing the model equations, state the change as an equation in
  your summary so Robert can check it.
- Prefer small, reviewable changes. Commit after each working step (the
  project folder is a git repository, branch `main`).
- Never install software or drivers without asking.
